import 'dart:async';
import 'dart:math' as math;

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/foundation.dart'
    show precisionErrorTolerance, setEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:super_sliver_list/super_sliver_list.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/ai_task_orchestrator.dart';
import '../../core/avatar_cache.dart';
import '../../core/debug/content_ir_skeleton.dart';
import '../../core/debug/debug_hub.dart';
import '../../core/deferred_work.dart';
import '../../core/external_ai_handoff.dart';
import '../../core/forum_link_router.dart';
import '../../core/providers.dart';
import '../../core/network_policy_monitor.dart';
import '../../core/semantic/seed.dart';
import '../../core/settings_state.dart';
import '../ai_studio/ai_studio_ui_bridge.dart';
import '../ai_studio/ai_task_companion_widgets.dart';
import '../collections/post_note_sheets.dart';
import '../compose/editorial_composer.dart';
import '../compose/post_delivery.dart';
import '../feedback/editorial_error_recovery.dart';
import '../feedback/quick_feedback_popover.dart';
import '../gallery/image_gallery_page.dart';
import '../profile/inbox_controller.dart';
import '../profile/member_dossier_sheet.dart';
import '../search/contextual_find_bar.dart';
import '../search/similar_threads.dart';
import 'content_view.dart';
import 'image_reading_widgets.dart';
import 'editorial_video_widgets.dart';
import 'highlight_widgets.dart';
import 'minimap_outline_loader.dart';
import 'post_attachment.dart';
import 'post_image.dart';
import 'post_image_menu.dart';
import 'reader_sheets.dart';
import 'reply_ribbon.dart';
import 'selection_explanation.dart';
import 'similar_threads_footer.dart';
import 'thread_minimap_model.dart';
import 'thread_minimap_scrubber.dart';
import 'video_player_backend.dart';

enum _ReaderViewFilterMode { all, op, author, saved, video }

final class _JumpBackOrigin {
  const _JumpBackOrigin({
    required this.postId,
    required this.floor,
    required this.fromAiSummary,
    required this.inset,
    this.viewportPostId,
    this.viewportInset,
  });

  /// The post the user initiated the jump from (displayed in the pill).
  final String postId;
  final int? floor;
  final bool fromAiSummary;
  final double inset;

  /// When jumping from a floor that is visible further down in the viewport
  /// (not the topmost floor), record the viewport's topmost floor and inset so
  /// returning restores the exact scroll position.
  final String? viewportPostId;
  final double? viewportInset;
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
  VoidCallback? openReplyComposer;
  bool Function()? handleComposerEscape;
  bool Function()? cancelMinimapScrub;
  bool Function(int digit)? handleSelectionHighlightShortcut;
  bool Function()? handleHighlightEscape;
  VoidCallback? openFindBar;
  bool Function()? handleFindBarEscape;
  bool Function()? handleVideoEscape;
  Future<void> Function(String postId, {bool isAiCitation})? locatePost;
  Future<({String title, String boardId, List<Post> posts})> Function({
    LlmCancelToken? cancelToken,
    void Function(int, int)? onPage,
  })?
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
    this.onOpenThread,
    this.onOpenMemberTopics,
    this.onOpenAppearanceSettings,
    this.onOpenCollections,
    this.imageWidgetBuilder,
    this.galleryImageBuilder,
    this.videoSessionFactory,
  });

  final ThreadSelection selection;
  final bool isWide;
  final VoidCallback? onBack;
  final VoidCallback? onOpenAiSummary;
  final VoidCallback? onToggleAiSummary;
  final VoidCallback? onOpenAiQa;
  final ValueChanged<Post>? onAskFloor;
  final ValueChanged<ThreadSelection>? onOpenThread;
  final ValueChanged<MemberTopics>? onOpenMemberTopics;
  final ValueChanged<AppearanceSettingsTab>? onOpenAppearanceSettings;
  final ValueChanged<CollectionsLaunchIntent>? onOpenCollections;
  final ContentImageWidgetBuilder? imageWidgetBuilder;
  final GalleryImageWidgetBuilder? galleryImageBuilder;
  final EditorialVideoSessionFactory? videoSessionFactory;
  @override
  ConsumerState<ThreadReaderPane> createState() => _ThreadReaderPaneState();
}

/// Reading order and page dividers for one version of the loaded pages.
class _ReaderPageIndex {
  _ReaderPageIndex(Map<int, List<Post>> pages, this.opAuthorId, this.threadId) {
    final numbers = pages.keys.toList()..sort();
    firstPage = numbers.firstOrNull ?? 1;
    lastPage = numbers.lastOrNull ?? 1;
    for (final number in numbers) {
      final start = posts.length;
      for (final post in pages[number]!) {
        if (postsById.containsKey(post.id)) continue;
        postsById[post.id] = post;
        pageByPostId[post.id] = number;
        posts.add(post);
      }
      if (number != firstPage && start < posts.length) {
        pageStarts[posts[start].id] = number;
      }
    }
  }

  final String? opAuthorId;
  final String threadId;
  late final int firstPage;
  late final int lastPage;
  final posts = <Post>[];
  final postsById = <String, Post>{};
  final pageStarts = <String, int>{};
  final dividerKeys = <String, GlobalKey>{};
  final pageByPostId = <String, int>{};
  late final opPosts = posts.where((p) => p.authorId == opAuthorId).toList();

  late final _missingReplyIds = <String>{
    for (final post in posts)
      if (!post.isDeleted)
        for (final block in leadingReplyBlocks(post.content))
          for (final target in block.inlines.cast<PostRefInline>())
            if ((target.threadId == null || target.threadId == threadId) &&
                !postsById.containsKey(target.postId))
              target.postId,
  };
  Future<Map<String, Post>>? _cachedReplyTargets;

  Future<Map<String, Post>>? cachedReplyTargets(ForumRepository repository) {
    if (_missingReplyIds.isEmpty) return null;
    return _cachedReplyTargets ??= repository
        .loadCachedPostsByIds(threadId, _missingReplyIds)
        .catchError((Object _) => const <String, Post>{});
  }

  Future<Map<String, CachedThreadLinkMeta>>? _cachedLinkMetas;
  bool _scannedLinkMetas = false;

  Future<Map<String, CachedThreadLinkMeta>>? cachedLinkMetas(
    ForumRepository repository,
    ForumLinkTarget? Function(String rawUrl) resolveLink, {
    void Function(Object error, StackTrace stack, Post post)? onResolveError,
  }) {
    if (_scannedLinkMetas) return _cachedLinkMetas;
    _scannedLinkMetas = true;
    final ids = <String>{};
    void collectBlocks(Post post, List<Block> blocks) {
      for (final block in blocks) {
        if (block is TextBlock) {
          for (final inline in block.inlines) {
            if (inline is! TextRun) continue;
            final url = inline.href ?? inline.text.trim();
            if (url.isEmpty) continue;
            try {
              final target = resolveLink(url);
              if (target is ThreadLinkTarget) {
                ids.add(target.threadId);
              }
            } catch (error, stack) {
              onResolveError?.call(error, stack, post);
            }
          }
        } else if (block is QuoteBlock) {
          collectBlocks(post, block.blocks);
        }
      }
    }

    for (final post in posts) {
      if (post.isDeleted) continue;
      collectBlocks(post, post.content.blocks);
    }
    if (ids.isEmpty) return null;
    return _cachedLinkMetas = repository
        .loadCachedThreadLinkMetas(ids)
        .catchError((Object _) => const <String, CachedThreadLinkMeta>{});
  }
}

typedef _AnchorPage = ({
  ThreadPage page,
  String? replyPostId,
  bool preview,
  ForumException? refreshError,
});

class _ThreadReaderPaneState extends ConsumerState<ThreadReaderPane>
    with SelectionExplanation<ThreadReaderPane> {
  final ScrollController _scrollController = ScrollController();
  final ListController _listController = ListController();

  final Map<int, List<Post>> _loadedPages = <int, List<Post>>{};
  final Map<int, List<Post>> _minimapCachedPages = <int, List<Post>>{};
  final Set<int> _loadingPages = <int>{};
  final Map<String, GlobalKey> _postKeys = <String, GlobalKey>{};
  final GlobalKey<ThreadMinimapOverlayState> _minimapKey =
      GlobalKey<ThreadMinimapOverlayState>();
  final ValueNotifier<({double start, double end, int currentPage})>
  _minimapViewport =
      ValueNotifier<({double start, double end, int currentPage})>((
        start: 0.0,
        end: 0.1,
        currentPage: 1,
      ));
  final ValueNotifier<int> _minimapScrollPulse = ValueNotifier<int>(0);
  final GlobalKey _mobileHeaderKey = GlobalKey();
  final GlobalKey _mobileStripsKey = GlobalKey();
  final _measuredMobileHeaderHeight = ValueNotifier((
    masthead: 44.0,
    strips: 0.0,
  ));
  static const _mobileScrimHeight = 68.0;
  int _minimapRevision = 0;

  /// Bumped when cached video metadata changes; video titles and badges feed
  /// the video filter and the minimap analysis.
  int _videoCacheRevision = 0;
  final MinimapAnalysisCache _minimapAnalysis = MinimapAnalysisCache();
  late final MinimapOutlineLoader _minimapOutline;
  IdleTask? _favoritesWatchTask;
  ThreadMinimapSnapshot? _minimapSnapshot;
  int _minimapSnapshotRevision = -1;
  LlmCancelToken? _minimapPrefetchCancel;
  late final ActiveReadFlusher _readFlusher;
  late final ReaderKeyboardHandle _keyboardHandle;
  late final Prefetcher _prefetcher;
  final ReaderVideoPlaybackCoordinator _videoCoordinator =
      ReaderVideoPlaybackCoordinator();

  String _title = '';
  String _boardId = '';
  String? _typeLabel;
  int _totalPages = 1;
  bool _initialLoading = true;
  bool _noticeDisplayed = false;
  String? _errorMessage;
  bool _isOffline = false;
  int _generation = 0;

  final _currentReadingPage = ValueNotifier<int>(1);
  final _readingPosition = ValueNotifier<({double progress, int? floor})>((
    progress: 0,
    floor: null,
  ));
  // Keep the entry snapshot while this visit writes new progress and navigates pages.
  late Future<ReadProgress?> _entryProgress;
  ReadProgress? _entrySnapshot;
  String? _lastVisiblePostId;
  int? _lastVisibleSortKey;

  bool _positionUpdateScheduled = false;
  bool _watchPageDivider = false;
  bool _awaitingAnchorLayout = false;
  bool _positioningReply = false;
  bool _checkingReplies = false;
  bool _movedFromPreview = false;
  VoidCallback? _showRefreshedReplies;
  ForumException? _replyLandingError;
  double? _replyLandingOffset;
  String? _replyLandingPostId;
  Timer? _readFlushDebounce;

  // Scroll-linked header title + contextual mobile chrome hiding
  final _chrome = ValueNotifier((showTitle: false, hidden: false));
  double _lastScrollPixels = 0;

  // Live unified view filter (`all` / `op` / `author` / `saved` / `video`)
  ({String postId, int sortKey, double inset})? _filterOrigin;
  String? _opAuthorId;
  int? _resolvingOp;
  String? _filterAuthorId;
  String? _filterAuthorName;
  bool _filterSavedOnly = false;
  bool _filterVideoOnly = false;
  final GlobalKey _viewFilterButtonKey = GlobalKey();

  _ReaderViewFilterMode get _viewFilterMode {
    if (_filterSavedOnly) return _ReaderViewFilterMode.saved;
    if (_filterVideoOnly) return _ReaderViewFilterMode.video;
    if (_filterAuthorId != null) {
      if (_opAuthorId != null && _filterAuthorId == _opAuthorId) {
        return _ReaderViewFilterMode.op;
      }
      return _ReaderViewFilterMode.author;
    }
    return _ReaderViewFilterMode.all;
  }

  bool get _hasActiveViewFilter =>
      _filterSavedOnly || _filterVideoOnly || _filterAuthorId != null;
  // Discourse-style active reading duration tracker (pauses after 90s idle)
  static const Duration _readingIdleTimeout = Duration(seconds: 90);
  DateTime? _activeReadSegmentStart;
  DateTime? _lastReadingInteraction;
  int _pendingActiveSeconds = 0;

  // Jump-back context pill after quote / PostRef / AI [n] citation jump
  _JumpBackOrigin? _jumpBackOrigin;
  Timer? _jumpBackTimer;

  // 650ms spotlight state after quote / AI `[n]` jump
  String? _spotlightPostId;
  bool _spotlightIsAi = false;
  Timer? _spotlightTimer;

  final GlobalKey _typographyButtonKey = GlobalKey();
  bool _typographySheetOpen = false;

  // Live inline AI brief card (progressive disclosure below OP hero)
  StoredSummary? _cachedSummary;
  bool _dismissedInlineNudge = false;
  StreamSubscription<StoredSummary?>? _summarySub;

  // Live per-thread saved post notes (`local_post_note`) & remote favorite toggle state
  List<LocalPostNote> _threadNotes = const <LocalPostNote>[];
  Map<String, LocalPostNote> _threadNotesByPostId =
      const <String, LocalPostNote>{};
  int _notesRevision = 0;
  StreamSubscription<List<LocalPostNote>>? _threadNotesSub;
  Set<String> _favoriteThreadIds = const <String>{};
  List<LocalPostHighlight> _threadHighlights = const <LocalPostHighlight>[];
  Map<String, List<LocalPostHighlight>> _highlightsByPostId =
      const <String, List<LocalPostHighlight>>{};
  StreamSubscription<List<LocalPostHighlight>>? _threadHighlightsSub;
  String? _expandedHighlightId;
  String? _editingHighlightId;
  String? _quickActionHighlightId;
  HighlightColor? _minimapColorFocus;
  bool _minimapVideoFocus = false;
  void Function()? _videoCacheUnsub;
  Timer? _videoMinimapRefreshDebounce;
  final HighlightSelectionTracker _selectionTracker =
      HighlightSelectionTracker();
  StreamSubscription<Set<String>>? _favIdsSub;
  bool _favoriteBusy = false;

  // Reader non-intrusive bottom toast pill for post bookmarking / undo / add-note
  ({
    String message,
    String? primaryLabel,
    VoidCallback? onPrimary,
    String? secondaryLabel,
    VoidCallback? onSecondary,
  })?
  _bookmarkToast;
  Timer? _bookmarkToastTimer;

  // Return-to-Collections pill when entered from Collections ("收藏")
  bool _showReturnToCollections = false;
  bool _showReturnToDaily = false;

  // Scheme A reply composer dock state (A2 floating pen pill -> compact / expanded / minimized)
  ReplyDockMode _replyDockMode = ReplyDockMode.resting;
  double _desktopDockHeight = 320;
  ComposeDraft? _threadDraft;
  StreamSubscription<ComposeDraft?>? _threadDraftSub;
  StreamSubscription<Object?>? _unattendedReplySub;
  ComposeTarget? _pendingReplyTarget;
  ReplyTargetMode _pendingReplyMode = ReplyTargetMode.reply;
  final GlobalKey<EditorialComposerWorkspaceState> _composerKey =
      GlobalKey<EditorialComposerWorkspaceState>();
  String _lastSelectedText = '';

  // Contextual in-thread find bar (default collapsed, on-demand across all cached pages)
  bool _findBarOpen = false;
  final TextEditingController _findCtrl = TextEditingController();
  final FocusNode _findFocus = FocusNode();
  String _findQuery = '';
  ThreadCachedSearchResult? _findResult;
  int _findMatchIndex = 0;
  Timer? _findDebounce;
  int _findGen = 0;
  StreamSubscription<void>? _imageUpdates;
  String? get _activeFindHitPostId {
    final hits = _findResult?.hits;
    if (hits == null || hits.isEmpty) return null;
    return hits[_findMatchIndex % hits.length].postId;
  }

  void _openFindBar() {
    _revealChrome();
    // The find status counts cached pages, so it needs the outline now.
    _minimapOutline.urgent(widget.selection.threadId);
    if (!_findBarOpen) {
      setState(() => _findBarOpen = true);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _findFocus.requestFocus();
    });
    if (_findQuery.trim().isNotEmpty) {
      unawaited(_runInThreadFind(_findQuery, jumpToFirst: false));
    }
  }

  void _closeFindBar() {
    if (!_findBarOpen) return;
    _findFocus.unfocus();
    setState(() => _findBarOpen = false);
  }

  void _clearFindQuery() {
    _findDebounce?.cancel();
    _findCtrl.clear();
    setState(() {
      _findQuery = '';
      _findResult = null;
      _findMatchIndex = 0;
    });
  }

  bool _handleFindBarEscape() {
    if (_findFocus.hasFocus) {
      _findFocus.unfocus();
      return true;
    }
    if (_findBarOpen) {
      _closeFindBar();
      return true;
    }
    if (_findQuery.isNotEmpty) {
      _clearFindQuery();
      return true;
    }
    return false;
  }

  void _onFindQueryChanged(String value) {
    setState(() {
      _findQuery = value;
      _findMatchIndex = 0;
    });
    _findDebounce?.cancel();
    _findDebounce = Timer(const Duration(milliseconds: 90), () {
      if (mounted) unawaited(_runInThreadFind(value, jumpToFirst: true));
    });
  }

  Future<void> _runInThreadFind(String raw, {required bool jumpToFirst}) async {
    final gen = ++_findGen;
    final q = raw.trim();
    if (q.isEmpty) {
      if (mounted) {
        setState(() {
          _findResult = null;
          _findMatchIndex = 0;
        });
      }
      return;
    }
    try {
      final res = await ref
          .read(unifiedLocalSearchStoreProvider)
          .searchThreadCachedPages(widget.selection.threadId, q);
      if (!mounted || gen != _findGen) return;
      setState(() {
        final selected = jumpToFirst ? null : _activeFindHitPostId;
        _findResult = res;
        _findMatchIndex = selected == null
            ? 0
            : math.max(0, res.hits.indexWhere((h) => h.postId == selected));
      });
      if (jumpToFirst && res.hits.isNotEmpty) {
        unawaited(locatePost(res.hits.first.postId));
      }
    } catch (_) {}
  }

  void _stepFindMatch(int delta) {
    final hits = _findResult?.hits ?? const <ThreadFloorSearchHit>[];
    if (hits.isEmpty) return;
    final next = (_findMatchIndex + delta + hits.length) % hits.length;
    setState(() => _findMatchIndex = next);
    unawaited(locatePost(hits[next].postId));
  }

  void _promoteFindToGlobalSearch() {
    ref
        .read(globalSearchLauncherProvider)
        .openSearch
        ?.call(initialQuery: _findQuery.trim());
  }

  StreamSubscription<_AnchorPage>? _anchorSub;
  LlmCancelToken? _anchorCancel;

  String get _scopeKey => 'thread:${widget.selection.threadId}';

  _ReaderPageIndex? _cachedIndex;
  _ReaderPageIndex get _index => _cachedIndex ??= _ReaderPageIndex(
    _loadedPages,
    _opAuthorId,
    widget.selection.threadId,
  );
  List<Post> get _allPosts => _index.posts;
  bool _postHasRecognizedVideos(Post post) {
    final resolver = ref.read(appDependenciesProvider).videoMediaResolver;
    return ThreadMinimapSnapshot.postHasVideos(
      post.content,
      peekResolvedVideo: resolver.peekCached,
    );
  }

  int get _loadedVideoPostCount {
    final resolver = ref.read(appDependenciesProvider).videoMediaResolver;
    var count = 0;
    for (final p in _allPosts) {
      if (!p.isDeleted &&
          ThreadMinimapSnapshot.postHasVideos(
            p.content,
            peekResolvedVideo: resolver.peekCached,
          )) {
        count++;
      }
    }
    return count;
  }

  Object? _visiblePostsKey;
  List<Post> _visiblePostsMemo = const <Post>[];

  /// Read on every scroll tick (minimap viewport, reading position), so the
  /// filtered list is cached until an input changes. `_index` is rebuilt
  /// whenever the loaded pages or the original poster change.
  List<Post> get _visiblePosts {
    final key = (
      _index,
      _filterSavedOnly,
      _filterVideoOnly,
      _filterAuthorId,
      _threadNotesByPostId,
      _videoCacheRevision,
    );
    if (key != _visiblePostsKey) {
      _visiblePostsMemo = _computeVisiblePosts();
      _visiblePostsKey = key;
    }
    return _visiblePostsMemo;
  }

  List<Post> _computeVisiblePosts() {
    if (_filterSavedOnly) {
      return _allPosts
          .where((p) => _threadNotesByPostId.containsKey(p.id))
          .toList();
    }
    if (_filterVideoOnly) {
      final resolver = ref.read(appDependenciesProvider).videoMediaResolver;
      return _allPosts
          .where(
            (p) =>
                !p.isDeleted &&
                ThreadMinimapSnapshot.postHasVideos(
                  p.content,
                  peekResolvedVideo: resolver.peekCached,
                ),
          )
          .toList();
    }
    final targetId = _filterAuthorId;
    if (targetId == null) return _allPosts;
    if (targetId == _opAuthorId) return _index.opPosts;
    return _allPosts.where((p) => p.authorId == targetId).toList();
  }

  /// Items shown in `saved` mode: interleave loaded live [Post]s and uncached
  /// [LocalPostNote] snapshots strictly ordered by floor ascending.
  List<({Post? post, LocalPostNote? uncachedNote})>
  get _savedViewInterleavedItems {
    final loadedByPostId = <String, Post>{for (final p in _allPosts) p.id: p};
    final sortedNotes = List<LocalPostNote>.of(_threadNotes)
      ..sort((a, b) {
        final fa = a.floor ?? 1 << 20;
        final fb = b.floor ?? 1 << 20;
        if (fa != fb) return fa.compareTo(fb);
        return a.savedAt.compareTo(b.savedAt);
      });
    return <({Post? post, LocalPostNote? uncachedNote})>[
      for (final note in sortedNotes)
        if (loadedByPostId.containsKey(note.postId))
          (post: loadedByPostId[note.postId], uncachedNote: null)
        else
          (post: null, uncachedNote: note),
    ];
  }

  int get _minLoadedPage => _index.firstPage;
  int get _maxLoadedPage => _index.lastPage;

  Object? _newRepliesKey;
  ({String firstPostId, String countLabel})? _newRepliesMemo;

  /// Cached per input set: the minimap layer asks on every viewport tick.
  ({String firstPostId, String countLabel})? _newReplies(List<Post> posts) {
    final key = (
      posts,
      _allPosts,
      _entrySnapshot,
      _minLoadedPage,
      _maxLoadedPage,
      _totalPages,
      _filterAuthorId,
      widget.selection.replyCount,
    );
    if (key != _newRepliesKey) {
      _newRepliesMemo = _computeNewReplies(posts);
      _newRepliesKey = key;
    }
    return _newRepliesMemo;
  }

  ({String firstPostId, String countLabel})? _computeNewReplies(
    List<Post> posts,
  ) {
    final entry = _entrySnapshot;
    if (entry == null) return null;
    String? firstPostId;
    var loadedNewCount = 0;
    final firstPost = _minLoadedPage == 1 ? _allPosts.firstOrNull : null;
    for (final post in posts) {
      if ((post.floor == null && post.id == firstPost?.id) ||
          !entry.isNewReply(post)) {
        continue;
      }
      firstPostId ??= post.id;
      loadedNewCount++;
    }
    if (firstPostId == null) return null;
    if (_maxLoadedPage >= _totalPages) {
      return (firstPostId: firstPostId, countLabel: '$loadedNewCount 条');
    }
    final currentCount = widget.selection.replyCount;
    final previousCount = entry.lastReadReplyCount;
    if (_filterAuthorId == null &&
        currentCount != null &&
        previousCount != null) {
      final estimated = currentCount - previousCount;
      if (estimated >= loadedNewCount) {
        return (firstPostId: firstPostId, countLabel: '$estimated 条');
      }
    }
    return (firstPostId: firstPostId, countLabel: '$loadedNewCount+ 条');
  }

  int _resolveCurrentReadingPage() =>
      _pageNumberForPost(_lastVisiblePostId).clamp(1, math.max(1, _totalPages));

  void _storePage(ThreadPage page) {
    _totalPages = math.max(_totalPages, page.totalPages);
    _loadedPages[page.page] = page.posts;
    _minimapCachedPages[page.page] = page.posts;
    _minimapRevision++;
    final author = _originalPoster(page);
    if (author != null) _opAuthorId = author;
    _cachedIndex = null;
    _currentReadingPage.value = _resolveCurrentReadingPage();
    _scheduleReadingPositionUpdate();
  }

  /// Starts the full-thread minimap read once the first page is on screen.
  /// Skipped while the minimap is off; enabling it schedules the read.
  void _maybeScheduleMinimapOutline() {
    if (!ref.read(appSettingsProvider).readerMinimapEnabled) return;
    _minimapOutline.schedule(widget.selection.threadId);
  }

  void _mergeMinimapOutline(String threadId, Map<int, List<Post>> pages) {
    if (!mounted || widget.selection.threadId != threadId) return;
    // Mounted and dwell-peeked pages are at least as fresh as the outline.
    final missing = <int, List<Post>>{
      for (final entry in pages.entries)
        if (!_loadedPages.containsKey(entry.key) &&
            !_minimapCachedPages.containsKey(entry.key))
          entry.key: entry.value,
    };
    if (missing.isEmpty) return;
    setState(() {
      _minimapCachedPages.addAll(missing);
      _minimapRevision++;
    });
  }

  ThreadMinimapSnapshot _buildMinimapSnapshot(
    List<Post> visiblePosts,
    ({String firstPostId, String countLabel})? newReplies,
  ) {
    final versionKey = Object.hash(
      _minimapRevision,
      _totalPages,
      _opAuthorId,
      _filterAuthorId,
      _filterSavedOnly,
      _filterVideoOnly,
      _cachedSummary?.createdAt,
      _cachedSummary?.citations.length,
      _entrySnapshot?.lastReadPostId,
      newReplies?.firstPostId,
      widget.selection.replyCount,
      _notesRevision,
      _minimapColorFocus,
      _minimapVideoFocus,
      _threadHighlights.length,
    );
    if (_minimapSnapshot != null && _minimapSnapshotRevision == versionKey) {
      return _minimapSnapshot!;
    }
    final merged = <int, List<Post>>{..._minimapCachedPages, ..._loadedPages};
    final videoResolver = ref.read(appDependenciesProvider).videoMediaResolver;
    final built = ThreadMinimapSnapshot.build(
      totalPages: _totalPages,
      cachedPages: merged,
      opAuthorId: _opAuthorId,
      filterAuthorId: _filterAuthorId,
      savedOnlyFilter: _filterSavedOnly,
      videoOnlyFilter: _filterVideoOnly,
      videoFocusFilter: _minimapVideoFocus,
      summary: _cachedSummary,
      knownReplyCount: widget.selection.replyCount,
      lastReadPostId: _entrySnapshot?.lastReadPostId,
      newRepliesStartPostId: newReplies?.firstPostId,
      savedNotes: _threadNotes,
      highlights: _threadHighlights,
      highlightColorFilter: _minimapColorFocus,
      peekResolvedVideo: videoResolver.peekCached,
      analysisCache: _minimapAnalysis,
    );
    _minimapSnapshot = built;
    _minimapSnapshotRevision = versionKey;
    _scheduleReadingPositionUpdate();
    return built;
  }

  ({double start, double end, int currentPage}) _currentViewportMinimapMetrics([
    ThreadMinimapSnapshot? snapshotOverride,
  ]) {
    final posts = _visiblePosts;
    final range = _listController.isAttached
        ? _listController.visibleRange
        : null;
    final pageSpan = (_maxLoadedPage - _minLoadedPage + 1).clamp(1, 9999);
    final total = math.max(1, _totalPages);
    final currentPage = _currentReadingPage.value;
    if (range == null || posts.isEmpty) {
      final p = _readingPosition.value.progress.clamp(0.0, 1.0);
      final span = (1.0 / total).clamp(0.02, 0.25);
      return (
        start: p,
        end: (p + span).clamp(0.0, 1.0),
        currentPage: currentPage,
      );
    }

    // Map the actual top & bottom visible posts directly onto the minimap's
    // proportional floor coordinates so the viewport box matches the exact
    // posts on screen — even when pages have unequal lengths (short last page)
    // or an author filter is active.
    final snap = snapshotOverride ?? _minimapSnapshot;
    final firstIdx = range.$1.clamp(0, posts.length - 1);
    final lastIdx = range.$2.clamp(firstIdx, posts.length - 1);
    if (snap != null) {
      ({double start, double end})? firstBand;
      for (var i = firstIdx; i <= lastIdx; i++) {
        firstBand = snap.postProgressRange(posts[i].id);
        if (firstBand != null) break;
      }
      ({double start, double end})? lastBand;
      for (var i = lastIdx; i >= firstIdx; i--) {
        lastBand = snap.postProgressRange(posts[i].id);
        if (lastBand != null) break;
      }
      if (firstBand != null && lastBand != null) {
        // Refine sub-floor visibility for tall posts when their RenderBox is laid out.
        var s = firstBand.start;
        final firstPost = posts[firstIdx];
        if (snap.postProgressRange(firstPost.id) == firstBand) {
          final frac = _postVisibleRangeFraction(firstPost.id);
          if (frac != null) {
            s = firstBand.start + (firstBand.end - firstBand.start) * frac.$1;
          }
        }
        var e = lastBand.end;
        final lastPost = posts[lastIdx];
        if (snap.postProgressRange(lastPost.id) == lastBand) {
          final frac = _postVisibleRangeFraction(lastPost.id);
          if (frac != null) {
            e = lastBand.start + (lastBand.end - lastBand.start) * frac.$2;
          }
        }
        // When scrolled all the way to the very end of the final page (e.g. a
        // short thread whose footer padding sits below the last post), snap `e`
        // cleanly to 1.0 so the edge handle reaches the exact bottom of the track.
        if (_maxLoadedPage >= _totalPages &&
            _scrollController.hasClients &&
            _scrollController.position.hasContentDimensions) {
          final pos = _scrollController.position;
          if (pos.maxScrollExtent > 0 &&
              pos.pixels >= pos.maxScrollExtent - 1.5) {
            e = 1.0;
          }
        }
        s = s.clamp(0.0, 1.0).toDouble();
        e = e.clamp(math.min<double>(1.0, s + 0.008), 1.0).toDouble();
        return (start: s, end: e, currentPage: currentPage);
      }
    }

    final count = math.max(1, posts.length);
    final startRatio = firstIdx / count;
    final endRatio = (lastIdx + 1) / count;
    final start = (((_minLoadedPage - 1) + startRatio * pageSpan) / total)
        .clamp(0.0, 1.0)
        .toDouble();
    final end = (((_minLoadedPage - 1) + endRatio * pageSpan) / total)
        .clamp(math.min<double>(1.0, start + 0.01), 1.0)
        .toDouble();
    return (start: start, end: end, currentPage: currentPage);
  }

  /// Returns `(topFraction, bottomFraction)` in `[0, 1]` representing which
  /// vertical slice of [postId]'s rendered card is currently inside the viewport.
  /// Must only be called when layout is clean (scroll / post-frame).
  (double, double)? _postVisibleRangeFraction(String postId) {
    if (!_scrollController.hasClients) return null;
    final box = _postKeys[postId]?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final height = box.size.height;
    if (height <= 1.0) return null;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) return null;
    // Verify every RenderBox ancestor up to the viewport has completed layout
    // so `getOffsetToReveal` never asserts on a dirty RenderIndexedSemantics.
    RenderObject? cursor = box;
    while (cursor != null && cursor != viewport) {
      if (cursor is RenderBox && !cursor.hasSize) return null;
      cursor = cursor.parent;
    }
    final topOffset = viewport.getOffsetToReveal(box, 0).offset;
    if (!topOffset.isFinite) return null;
    final pos = _scrollController.position;
    final visibleTop = (pos.pixels - topOffset).clamp(0.0, height);
    final visibleBottom = (pos.pixels + pos.viewportDimension - topOffset)
        .clamp(visibleTop, height);
    return (visibleTop / height, visibleBottom / height);
  }

  void _syncMinimapViewport() {
    if (_allPosts.isEmpty && _minimapCachedPages.isEmpty) return;
    final next = _currentViewportMinimapMetrics();
    final prev = _minimapViewport.value;
    if ((next.start - prev.start).abs() > 0.0015 ||
        (next.end - prev.end).abs() > 0.0015 ||
        next.currentPage != prev.currentPage) {
      _minimapViewport.value = next;
    }
  }

  Future<void> _handleMinimapDwellPrefetch(
    int page,
    LlmCancelToken cancelToken,
  ) async {
    final threadId = widget.selection.threadId;
    final gen = _generation;
    _minimapPrefetchCancel?.cancel();
    _minimapPrefetchCancel = null;
    // The mounted page already feeds the minimap.
    if (_loadedPages.containsKey(page)) return;
    _minimapPrefetchCancel = cancelToken;
    try {
      // Local-first: a cached page paints at once and only a stale page
      // revalidates, sharing the request with a scroll that reaches it.
      final pages = _readingRepository.watchThreadPage(
        threadId,
        PageNumber(page),
        priority: RequestPriority.prefetch,
        scope: '$_scopeKey:minimap_peek',
        cancellation: cancelToken,
      );
      await for (final fetched in pages) {
        if (cancelToken.isCancelled ||
            !mounted ||
            gen != _generation ||
            widget.selection.threadId != threadId) {
          return;
        }
        setState(() {
          _minimapCachedPages[fetched.page] = fetched.posts;
          if (fetched.totalPages > _totalPages) {
            _totalPages = fetched.totalPages;
          }
          _minimapRevision++;
        });
      }
    } catch (_) {
      // Cancelled or transient network error during speculative dwell peek.
    } finally {
      if (_minimapPrefetchCancel == cancelToken) {
        _minimapPrefetchCancel = null;
      }
    }
  }

  void _handleMinimapJump({
    required int page,
    String? postId,
    int? floor,
    required double progress,
    double? withinPostFraction,
  }) {
    final originPostId = _lastVisiblePostId;
    final originFloor = _readingPosition.value.floor;
    final currentFloor = originFloor ?? 1;
    final perPage =
        _minimapSnapshot?.estimatedPerPage ??
        _loadedPages.values.firstOrNull?.length ??
        50;
    final targetFloor = floor ?? ((page - 1) * math.max(1, perPage) + 1);
    final shouldRecordJumpBack =
        originPostId != null &&
        originPostId != postId &&
        (targetFloor - currentFloor).abs() >= 6;

    if (shouldRecordJumpBack) {
      _jumpBackTimer?.cancel();
      setState(() {
        _jumpBackOrigin = _JumpBackOrigin(
          postId: originPostId,
          floor: originFloor,
          fromAiSummary: false,
          inset: math.max(0, _floorInset(originPostId)),
        );
        _revealChrome();
      });
      _jumpBackTimer = Timer(const Duration(seconds: 10), () {
        if (mounted) setState(() => _jumpBackOrigin = null);
      });
    }

    // If active view filter hides the jumped-to floor, clear filter smoothly.
    if (postId != null && _hasActiveViewFilter) {
      final matchesFilter = _visiblePosts.any((p) => p.id == postId);
      if (!matchesFilter) {
        setState(() {
          _filterOrigin = null;
          _filterAuthorId = null;
          _filterAuthorName = null;
          _filterSavedOnly = false;
          _filterVideoOnly = false;
        });
      }
    }

    final normalizedWithin = withinPostFraction?.clamp(0.0, 1.0).toDouble();

    // 1. Target post is already mounted in the active SuperSliverList.
    if (postId != null && _visiblePosts.any((p) => p.id == postId)) {
      if (normalizedWithin != null && _scrollController.hasClients) {
        if (_scrollWithinLoadedPost(postId, normalizedWithin)) {
          return;
        }
        // Target tall post isn't laid out yet: jump to its start first, then
        // refine once its RenderBox height is measured on the next frame.
        _jumpToLoadedPost(postId, animate: false, alignment: 0.0);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _scrollWithinLoadedPost(postId, normalizedWithin);
        });
        return;
      }
      _jumpToLoadedPost(postId, animate: false, alignment: 0.04);
      _triggerSpotlight(postId, isAi: false);
      return;
    }

    // 2. Target post belongs to a different page (cached or uncached):
    //    re-anchor cleanly to that page and land on the exact floor (and
    //    within-post fraction for long posts) once laid out.
    if (postId != null) {
      unawaited(
        _loadAnchor(
          PageNumber(page),
          force: false,
          navigate: true,
          highlightPostId: postId,
          highlightIsAi: false,
          withinPostFraction: normalizedWithin,
        ),
      );
      return;
    }

    // 3. Uncached page jump: re-anchor to the target page.
    _navigateToPage(PageNumber(page));
  }

  /// Scrolls smoothly to [withinFraction] (`0.0..1.0`) inside an already-laid-out
  /// tall post whose rendered height exceeds one viewport. Returns `true` when
  /// handled directly, or `false` if the post is not yet laid out or fits within
  /// one viewport.
  bool _scrollWithinLoadedPost(String postId, double withinFraction) {
    if (!_scrollController.hasClients) return false;
    final box = _postKeys[postId]?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) return false;
    final pos = _scrollController.position;
    if (box.size.height <= pos.viewportDimension) return false;
    final postTop = viewport.getOffsetToReveal(box, 0).offset;
    if (!postTop.isFinite) return false;
    final maxWithin = math.max(0.0, box.size.height - pos.viewportDimension);
    final targetOffset = (postTop + maxWithin * withinFraction)
        .clamp(pos.minScrollExtent, pos.maxScrollExtent)
        .toDouble();
    _scrollController.jumpTo(targetOffset);
    return true;
  }

  String? _originalPoster(ThreadPage page) {
    final first = page.posts.firstOrNull;
    final op =
        page.posts.where((p) => p.floor == 1).firstOrNull ??
        (page.page == 1 && first?.floor == null ? first : null);
    final id = op?.authorId;
    return id == null || id.isEmpty || id == '0' ? null : id;
  }

  Future<void> _readCachedOriginalPoster() async {
    final threadId = widget.selection.threadId;
    String? id;
    try {
      id = await _readingRepository.cachedOriginalPosterId(threadId);
    } catch (_) {
      // Floor one can still resolve the author if the local lookup fails.
      return;
    }
    if (!mounted ||
        widget.selection.threadId != threadId ||
        _opAuthorId != null ||
        id == null ||
        id.isEmpty ||
        id == '0') {
      return;
    }
    setState(() {
      _opAuthorId = id;
      _cachedIndex = null;
    });
  }

  @override
  void initState() {
    super.initState();
    _title = widget.selection.initialTitle ?? '加载中…';
    _boardId = widget.selection.boardId ?? '';
    _readFlusher = ref.read(activeReadFlusherProvider);
    _keyboardHandle = ref.read(readerKeyboardHandleProvider);
    _prefetcher = ref.read(prefetcherProvider);

    _readingRepository = ref.read(forumRepositoryProvider);
    _imageUpdates = _readingRepository.db
        .tableUpdates()
        .where(
          (events) => events.any(
            (e) =>
                e.table == 'ai_image_reading' ||
                e.table == 'local_image_text' ||
                e.table == 'local_image_source',
          ),
        )
        .listen((_) {
          if (mounted && _findBarOpen && _findQuery.trim().isNotEmpty) {
            unawaited(_runInThreadFind(_findQuery, jumpToFirst: false));
          }
        });
    // The page read goes first on the shared database connection. Its
    // checkpoint read is the only query the first page waits on.
    _entryProgress = _readingRepository.loadReadProgress(
      widget.selection.threadId,
    );
    unawaited(_readCachedOriginalPoster());
    _minimapOutline = MinimapOutlineLoader(
      source: _readingRepository.loadCachedThreadOutline,
      analysis: _minimapAnalysis,
      peekResolvedVideo: () =>
          ref.read(appDependenciesProvider).videoMediaResolver.peekCached,
      onReady: _mergeMinimapOutline,
    );
    ref.listenManual(
      appSettingsProvider.select((s) => s.readerMinimapEnabled),
      (_, enabled) {
        if (enabled && _allPosts.isNotEmpty) _maybeScheduleMinimapOutline();
      },
    );
    _profileStats = ref.read(profileStatsStoreProvider);
    _scrollController.addListener(_onScroll);
    _listController.addListener(_scheduleReadingPositionUpdate);
    _showReturnToCollections = widget.selection.returnToCollections;
    _showReturnToDaily = widget.selection.returnToDaily;
    if (widget.selection.filterAuthorId != null &&
        widget.selection.filterAuthorId!.isNotEmpty) {
      _filterAuthorId = widget.selection.filterAuthorId;
      _filterAuthorName = 'UID ${widget.selection.filterAuthorId}';
    }
    _watchThreadSummary();
    _watchThreadNotes();
    _watchThreadHighlights();
    _watchThreadDraft();
    _unattendedReplySub = ref
        .read(postDeliveriesProvider)
        .unattended
        .listen(_onUnattendedReply);
    // Only the toolbar star depends on favorites, which never moves layout.
    _favoritesWatchTask = runWhenIdle(
      _watchFavoriteThreadIds,
      debugLabel: 'reader favorites',
    );
    _videoCacheUnsub = ref
        .read(appDependenciesProvider)
        .videoMediaResolver
        .addCacheListener((_, _) {
          if (!mounted) return;
          _videoMinimapRefreshDebounce?.cancel();
          _videoMinimapRefreshDebounce = Timer(
            const Duration(milliseconds: 120),
            () {
              if (!mounted) return;
              _minimapAnalysis.invalidate();
              setState(() {
                _videoCacheRevision++;
                _minimapRevision++;
              });
            },
          );
        });
    unawaited(_loadSelection());
    _syncDiagnosticContext();
    if (widget.selection.openAiOnEnter && widget.onOpenAiSummary != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _triggerOpenAiOnEnter();
      });
    }
    if (widget.selection.openComposerOnEnter) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openReplyComposer();
      });
    }
  }

  void _watchFavoriteThreadIds() {
    _favIdsSub = ref
        .read(collectionsStoreProvider)
        .watchFavoriteThreadIds()
        .listen((ids) {
          if (!mounted || setEquals(ids, _favoriteThreadIds)) return;
          setState(() => _favoriteThreadIds = ids);
        });
  }

  void _triggerOpenAiOnEnter() {
    final intent = ref.read(aiStudioLaunchIntentProvider);
    if (intent != null &&
        intent.threadId == widget.selection.threadId &&
        intent.startInQa &&
        widget.onOpenAiQa != null) {
      widget.onOpenAiQa!();
      return;
    }
    widget.onOpenAiSummary?.call();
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

  void _watchThreadNotes() {
    unawaited(_threadNotesSub?.cancel());
    final store = ref.read(collectionsStoreProvider);
    final threadId = widget.selection.threadId;
    _threadNotesSub = store.watchThreadPostNotes(threadId).listen((notes) {
      if (!mounted || widget.selection.threadId != threadId) return;
      if (notes.isEmpty && _threadNotes.isEmpty) return;
      setState(() {
        _threadNotes = notes;
        _threadNotesByPostId = <String, LocalPostNote>{
          for (final n in notes) n.postId: n,
        };
        _notesRevision++;
        _minimapRevision++;
      });
    });
  }

  @override
  List<LocalPostHighlight> get savedExplanationRows => _threadHighlights;
  @override
  void displayExplanation(String? id) {
    _expandedHighlightId = id;
    _editingHighlightId = null;
    _quickActionHighlightId = null;
    _bookmarkToast = null;
  }

  @override
  void explanationMessage(String message) =>
      _showBookmarkToast(message: message);

  void _explain(
    Post post, {
    ResolvedHighlightSelection? selection,
    LocalPostHighlight? existing,
    SelectionExplainMode mode = SelectionExplainMode.explain,
  }) {
    final op = _allPosts.where((p) => p.floor == 1 && !p.isDeleted).firstOrNull;
    unawaited(
      explainSelection(
        threadId: widget.selection.threadId,
        threadTitle: _title,
        boardId: _boardId,
        boardName: ref.read(boardCatalogProvider).label(_boardId),
        post: post,
        page: _pageNumberForPost(post.id),
        isOp:
            post.floor == 1 ||
            (_opAuthorId != null && post.authorId == _opAuthorId),
        opExcerpt: op?.content.plainText() ?? _cachedSummary?.summaryMd,
        selection: selection,
        existing: existing,
        mode: mode,
      ),
    );
  }

  void _escalateToStudio(LocalPostHighlight hl, Post post) {
    prepareStudio(hl, post.floor);
    widget.onOpenAiQa?.call();
  }

  void _watchThreadHighlights() {
    unawaited(_threadHighlightsSub?.cancel());
    final store = ref.read(collectionsStoreProvider);
    final threadId = widget.selection.threadId;
    _threadHighlightsSub = store.watchHighlightsForThread(threadId).listen((
      items,
    ) {
      if (!mounted || widget.selection.threadId != threadId) return;
      final byPost = <String, List<LocalPostHighlight>>{};
      for (final hl in items) {
        byPost.putIfAbsent(hl.postId, () => <LocalPostHighlight>[]).add(hl);
      }
      setState(() {
        _threadHighlights = items;
        reconcileExplanation(items);
        _highlightsByPostId = byPost;
        if (_expandedHighlightId != null &&
            previewId != _expandedHighlightId &&
            !items.any((h) => h.id == _expandedHighlightId)) {
          _expandedHighlightId = null;
          _editingHighlightId = null;
        }
        if (_quickActionHighlightId != null &&
            !items.any((h) => h.id == _quickActionHighlightId)) {
          _quickActionHighlightId = null;
        }
        _notesRevision++;
        _minimapRevision++;
      });
    });
  }

  ({Post post, ExactBlockHighlightSelection selection})?
  _resolveExactHighlightSelection() {
    final exact = _selectionTracker.primarySelection;
    if (exact == null) return null;
    final post = _allPosts
        .where((p) => p.id == exact.postId && !p.isDeleted)
        .firstOrNull;
    if (post == null) return null;
    return (post: post, selection: exact);
  }

  Post? _resolveSelectedHighlightPost(String selectedText) {
    final exactHit = _resolveExactHighlightSelection();
    if (exactHit != null) return exactHit.post;
    final needle = selectedText.trim();
    if (needle.isEmpty) return null;
    if (_lastVisiblePostId != null) {
      final vis = _allPosts
          .where((p) => p.id == _lastVisiblePostId && !p.isDeleted)
          .firstOrNull;
      if (vis != null &&
          resolveHighlightSelectionInContent(vis.content, needle) != null) {
        return vis;
      }
    }
    for (final p in _visiblePosts) {
      if (p.isDeleted) continue;
      if (resolveHighlightSelectionInContent(p.content, needle) != null) {
        return p;
      }
    }
    return null;
  }

  HighlightColor get _lastBrushColor =>
      HighlightColor.parse(ref.read(appSettingsProvider).lastHighlightColorKey);

  Future<LocalPostHighlight?> _createHighlightFromSelection({
    required HighlightColor color,
    required bool openNoteEditor,
    String? textOverride,
    Post? postOverride,
    ExactBlockHighlightSelection? exactOverride,
  }) async {
    final exact = exactOverride ?? _selectionTracker.primarySelection;
    Post? post = postOverride;
    int blockIndex;
    int startOffset;
    int endOffset;
    String exactText;
    String prefix;
    String suffix;

    if (exact != null) {
      post ??= _allPosts
          .where((p) => p.id == exact.postId && !p.isDeleted)
          .firstOrNull;
      if (post == null || post.isDeleted) return null;
      blockIndex = exact.blockIndex;
      startOffset = exact.startOffset;
      endOffset = exact.endOffset;
      exactText = exact.exactText;
      prefix = exact.prefix;
      suffix = exact.suffix;
    } else {
      final rawText = (textOverride ?? _lastSelectedText).trim();
      if (rawText.isEmpty) return null;
      post ??= _resolveSelectedHighlightPost(rawText);
      if (post == null || post.isDeleted) return null;
      final resolved = resolveHighlightSelectionInContent(
        post.content,
        rawText,
      );
      if (resolved == null) return null;
      blockIndex = resolved.blockIndex;
      startOffset = resolved.startOffset;
      endOffset = resolved.endOffset;
      exactText = resolved.exactText;
      prefix = resolved.prefix;
      suffix = resolved.suffix;
    }

    unawaited(HapticFeedback.selectionClick());
    unawaited(
      ref
          .read(appSettingsProvider.notifier)
          .setLastHighlightColorKey(color.key),
    );
    final store = ref.read(collectionsStoreProvider);
    final hadNoteBefore = _threadNotesByPostId.containsKey(post.id);
    final created = await store.upsertHighlight(
      id: generateLocalHighlightId(post.id),
      threadId: widget.selection.threadId,
      threadTitle: _title,
      boardId: _boardId,
      boardName: ref.read(boardCatalogProvider).label(_boardId),
      post: post,
      color: color,
      blockIndex: blockIndex,
      startOffset: startOffset,
      endOffset: endOffset,
      exactText: exactText,
      prefix: prefix,
      suffix: suffix,
      page: _pageNumberForPost(post.id),
      isOp:
          post.floor == 1 ||
          (_opAuthorId != null && post.authorId == _opAuthorId),
    );
    if (!mounted) return created;
    setState(() {
      _lastSelectedText = '';
      _selectionTracker.clearAll();
      if (openNoteEditor) {
        cancelExplanation();
        _expandedHighlightId = created.id;
        _editingHighlightId = created.id;
        _quickActionHighlightId = null;
      }
    });
    if (!openNoteEditor) {
      _showBookmarkToast(
        message: '已落笔划线',
        primaryLabel: '+ 写批注',
        onPrimary: () {
          setState(() {
            cancelExplanation();
            _bookmarkToast = null;
            _expandedHighlightId = created.id;
            _editingHighlightId = created.id;
            _quickActionHighlightId = null;
          });
        },
        secondaryLabel: '撤销',
        onSecondary: () {
          setState(() => _bookmarkToast = null);
          unawaited(
            store.deleteHighlight(
              created.id,
              cleanupEmptyImplicitSnapshot: !hadNoteBefore,
            ),
          );
        },
      );
    }
    return created;
  }

  void _handleTapHighlight(LocalPostHighlight hl) {
    if (previewId == hl.id) {
      setState(() {
        cancelExplanation();
        displayExplanation(null);
      });
      return;
    }
    cancelExplanation();
    setState(() {
      if (hl.hasNote) {
        if (_expandedHighlightId == hl.id && _editingHighlightId != hl.id) {
          _expandedHighlightId = null;
          _editingHighlightId = null;
        } else {
          _expandedHighlightId = hl.id;
          _editingHighlightId = null;
          _quickActionHighlightId = null;
        }
      } else {
        if (_quickActionHighlightId == hl.id) {
          _quickActionHighlightId = null;
        } else {
          _quickActionHighlightId = hl.id;
          _expandedHighlightId = null;
          _editingHighlightId = null;
        }
      }
    });
  }

  Future<void> _changeHighlightColor(
    LocalPostHighlight hl,
    HighlightColor color,
  ) async {
    if (hl.color == color) return;
    unawaited(HapticFeedback.selectionClick());
    unawaited(
      ref
          .read(appSettingsProvider.notifier)
          .setLastHighlightColorKey(color.key),
    );
    await ref.read(collectionsStoreProvider).updateHighlightColor(hl.id, color);
  }

  Future<void> _saveHighlightNote(
    LocalPostHighlight hl,
    String noteText,
  ) async {
    await ref
        .read(collectionsStoreProvider)
        .updateHighlightNote(hl.id, noteText);
    if (!mounted) return;
    setState(() {
      _editingHighlightId = null;
      if (noteText.trim().isEmpty) {
        _expandedHighlightId = null;
      }
    });
    _showBookmarkToast(
      message: noteText.trim().isEmpty ? '已清空句级批注（保留划线）' : '已保存句级批注',
    );
  }

  Future<void> _deleteHighlightWithUndo(LocalPostHighlight hl) async {
    final store = ref.read(collectionsStoreProvider);
    final snapshotBefore = _threadNotesByPostId[hl.postId];
    final deleted = await store.deleteHighlight(
      hl.id,
      cleanupEmptyImplicitSnapshot: true,
    );
    if (!mounted || deleted == null) return;
    setState(() {
      if (_expandedHighlightId == hl.id) {
        _expandedHighlightId = null;
        _editingHighlightId = null;
      }
      if (_quickActionHighlightId == hl.id) {
        _quickActionHighlightId = null;
      }
    });
    _showBookmarkToast(
      message: '已移除划线',
      secondaryLabel: '撤销',
      onSecondary: () {
        setState(() => _bookmarkToast = null);
        unawaited(
          store.restoreHighlight(
            deleted.highlight,
            fallbackNote: deleted.implicitSnapshotBecameEmpty
                ? snapshotBefore
                : null,
          ),
        );
      },
    );
  }

  bool _handleSelectionHighlightDigitShortcut(int digit) {
    final color = switch (digit) {
      1 => HighlightColor.c1,
      2 => HighlightColor.c2,
      3 => HighlightColor.c3,
      4 => HighlightColor.c4,
      _ => null,
    };
    if (color == null) return false;
    final exactHit = _resolveExactHighlightSelection();
    if (exactHit != null) {
      unawaited(
        _createHighlightFromSelection(
          color: color,
          openNoteEditor: false,
          postOverride: exactHit.post,
          exactOverride: exactHit.selection,
        ),
      );
      return true;
    }
    if (_lastSelectedText.trim().isEmpty) return false;
    final post = _resolveSelectedHighlightPost(_lastSelectedText);
    if (post == null) return false;
    unawaited(
      _createHighlightFromSelection(
        color: color,
        openNoteEditor: false,
        postOverride: post,
      ),
    );
    return true;
  }

  bool _handleHighlightEscape() {
    if (explanationActive) {
      setState(() {
        cancelExplanation();
        displayExplanation(null);
      });
      return true;
    }
    if (_minimapColorFocus != null || _minimapVideoFocus) {
      setState(() {
        _minimapColorFocus = null;
        _minimapVideoFocus = false;
        _minimapRevision++;
      });
      return true;
    }
    if (_expandedHighlightId != null || _quickActionHighlightId != null) {
      setState(() {
        _expandedHighlightId = null;
        _editingHighlightId = null;
        _quickActionHighlightId = null;
      });
      return true;
    }
    return false;
  }

  bool _handleVideoEscape() {
    if (_videoCoordinator.hasFullscreen) {
      return false;
    }
    if (_videoCoordinator.activeKey != null) {
      unawaited(_videoCoordinator.stop());
      return true;
    }
    return false;
  }

  void _handleMinimapSelectHighlight(
    LocalPostNote note,
    LocalPostHighlight highlight,
  ) {
    final isLoaded = _allPosts.any((p) => p.id == note.postId);
    if (!isLoaded) {
      _openMinimapUncachedSnapshot(note, initialHighlightId: highlight.id);
      return;
    }
    if (_hasActiveViewFilter &&
        !_visiblePosts.any((p) => p.id == note.postId)) {
      setState(() {
        _filterAuthorId = null;
        _filterAuthorName = null;
        _filterSavedOnly = false;
        _filterVideoOnly = false;
      });
    }
    setState(() {
      cancelExplanation();
      _expandedHighlightId = highlight.id;
      _editingHighlightId = highlight.hasNote ? null : highlight.id;
      _quickActionHighlightId = null;
    });
    _jumpToLoadedPost(note.postId, animate: false, alignment: 0.06);
    _triggerSpotlight(note.postId, isAi: false);
  }

  void _watchThreadDraft() {
    unawaited(_threadDraftSub?.cancel());
    final siteId = ref.read(forumAdapterProvider).siteId;
    _threadDraftSub = ref
        .read(composeDraftStoreProvider)
        .watchThreadDraft(siteId, widget.selection.threadId)
        .listen((draft) {
          if (mounted) setState(() => _threadDraft = draft);
        });
  }

  /// Reports a reply whose composer was closed before the forum answered.
  void _onUnattendedReply(
    ({PostDelivery delivery, PostOutcome outcome}) event,
  ) {
    final draft = event.delivery.sent.draft;
    if (!mounted ||
        draft.kind != ComposeDraftKind.reply ||
        draft.threadId != widget.selection.threadId) {
      return;
    }
    switch (event.outcome) {
      case PostConfirmed(:final result):
        _showBookmarkToast(
          message: result.moderated
              ? result.message ?? '回复已提交，等待审核后显示'
              : '回复已发送',
          primaryLabel: result.moderated ? null : '查看',
          onPrimary: result.moderated
              ? null
              : () => unawaited(_handleReplySubmitted(result)),
        );
      case PostUnconfirmed():
      case PostFailed():
        _showBookmarkToast(
          message: '回复没有确认发出，草稿还在',
          primaryLabel: '查看',
          onPrimary: () {
            setState(() => _bookmarkToast = null);
            _openReplyComposer();
          },
        );
    }
  }

  bool get _supportsPosting =>
      ref.read(forumAdapterProvider) is WritableForumAdapter;

  bool get _supportsEditing =>
      ref.read(forumAdapterProvider) is EditableForumAdapter;

  bool _canEditPost(Post post) {
    if (!_supportsEditing || post.isDeleted) return false;
    if (post.canEdit) return true;
    final session = ref.read(currentSessionProvider);
    return session != null &&
        session.userId.isNotEmpty &&
        session.userId == post.authorId;
  }

  Future<void> _openEditPostModal(Post post) async {
    final adapter = ref.read(forumAdapterProvider);
    if (adapter is! EditableForumAdapter) return;
    final boardId = _boardId.isNotEmpty
        ? _boardId
        : (widget.selection.boardId ?? '');
    final boardName = boardId.isNotEmpty
        ? ref.read(boardCatalogProvider).label(boardId)
        : '';
    final postPage = _index.pageByPostId[post.id] ?? 1;
    final existingDraft = await ref
        .read(composeDraftStoreProvider)
        .getDraft(ComposeDraft.editPostDraftId(adapter.siteId, post.id));
    if (!mounted) return;
    final res = await openEditPostComposerModal(
      context,
      boardId: boardId,
      boardName: boardName,
      threadId: widget.selection.threadId,
      postId: post.id,
      page: postPage,
      threadTitle: _title,
      isFirstPost: post.floor == 1,
      initialDraft: existingDraft,
    );
    if (!mounted || res == null) return;
    if (res.deleted && post.floor == 1) {
      widget.onBack?.call();
      return;
    }
    unawaited(_loadSelection(force: true));
  }

  ComposeTarget _targetFromPost(Post post, {String? excerptOverride}) {
    final plain = (excerptOverride ?? post.content.plainText())
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final clipped = plain.length > 160 ? '${plain.substring(0, 160)}…' : plain;
    return ComposeTarget(
      postId: post.id,
      floor: post.floor,
      authorName: post.authorName,
      authorId: post.authorId,
      postedAt: post.postedAt,
      timeText: _formatFullPostTimestamp(post.postedAt),
      excerpt: clipped,
    );
  }

  void _openReplyComposer({
    Post? targetPost,
    ReplyTargetMode mode = ReplyTargetMode.reply,
    String? excerptOverride,
  }) {
    final target = targetPost != null
        ? _targetFromPost(targetPost, excerptOverride: excerptOverride)
        : null;
    void scrollToTargetPost() {
      if (targetPost == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _jumpToLoadedPost(targetPost.id, animate: true, alignment: 0.04);
      });
    }

    if (_replyDockMode == ReplyDockMode.compact ||
        _replyDockMode == ReplyDockMode.expanded) {
      if (target != null) {
        _composerKey.currentState?.setReplyTarget(target, mode: mode);
        scrollToTargetPost();
      } else {
        _composerKey.currentState?.focusEditor();
      }
      return;
    }
    setState(() {
      if (target != null) {
        _pendingReplyTarget = target;
        _pendingReplyMode = mode;
      } else if (_replyDockMode == ReplyDockMode.resting) {
        _pendingReplyTarget = null;
        _pendingReplyMode = ReplyTargetMode.reply;
      }
      _replyDockMode = ReplyDockMode.compact;
    });
    scrollToTargetPost();
  }

  bool _handleComposerEscape() {
    if (_composerKey.currentState?.handleAiEscape() ?? false) return true;
    if (_replyDockMode == ReplyDockMode.expanded) {
      setState(() => _replyDockMode = ReplyDockMode.compact);
      return true;
    }
    if (_replyDockMode == ReplyDockMode.compact) {
      unawaited(_composerKey.currentState?.flushDraftNow());
      setState(() => _replyDockMode = ReplyDockMode.resting);
      return true;
    }
    return false;
  }

  Future<void> _openReplyFullModal() async {
    final flushed = await _composerKey.currentState?.flushDraftNow();
    final draft =
        flushed ??
        await ref
            .read(composeDraftStoreProvider)
            .getThreadDraft(
              ref.read(forumAdapterProvider).siteId,
              widget.selection.threadId,
            );
    if (!mounted) return;
    setState(() => _replyDockMode = ReplyDockMode.resting);
    final boardId = _boardId.isNotEmpty
        ? _boardId
        : (widget.selection.boardId ?? '2');
    final boardName = ref.read(boardCatalogProvider).label(boardId);
    final res = await showReplyEditorDialog<PostSubmitResult>(
      context: context,
      title: '回复：$_title',
      builder: (dialogCtx) => EditorialComposerWorkspace(
        kind: ComposeDraftKind.reply,
        boardId: boardId,
        boardName: boardName,
        threadId: widget.selection.threadId,
        threadTitle: _title,
        initialDraft: draft ?? _threadDraft,
        initialTarget: _pendingReplyTarget,
        initialTargetMode: _pendingReplyMode,
        compact: false,
        isMobile: false,
        allowSplit: true,
        isFullModal: true,
        onDraftSaved: (saved) {
          if (mounted) _threadDraft = saved;
        },
        onSubmitted: (r) => closeComposerRoute(dialogCtx, r),
        onClose: () => Navigator.of(dialogCtx).pop(),
      ),
    );
    if (res != null && mounted) {
      await _handleReplySubmitted(res);
    }
  }

  Future<void> _handleReplySubmitted(PostSubmitResult result) async {
    if (!mounted) return;
    setState(() {
      _replyDockMode = ReplyDockMode.resting;
      _pendingReplyTarget = null;
      _pendingReplyMode = ReplyTargetMode.reply;
    });
    if (result.moderated) {
      _showBookmarkToast(message: result.message ?? '回复已提交，等待审核后显示');
      return;
    }
    _showBookmarkToast(message: '回复已发送，正在刷新至最新楼层');
    final targetLocator = result.postId != null && result.postId!.isNotEmpty
        ? ContainingPost(result.postId!)
        : const LastPage();
    await _loadAnchor(
      targetLocator,
      force: true,
      navigate: true,
      highlightPostId: result.postId,
      highlightIsAi: false,
    );
  }

  void _showBookmarkToast({
    required String message,
    String? primaryLabel,
    VoidCallback? onPrimary,
    String? secondaryLabel,
    VoidCallback? onSecondary,
  }) {
    _bookmarkToastTimer?.cancel();
    setState(() {
      _bookmarkToast = (
        message: message,
        primaryLabel: primaryLabel,
        onPrimary: onPrimary,
        secondaryLabel: secondaryLabel,
        onSecondary: onSecondary,
      );
    });
    _bookmarkToastTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _bookmarkToast = null);
    });
  }

  Future<void> _toggleThreadFavoriteRemote(bool currentlyFavorited) async {
    if (_favoriteBusy) return;
    final store = ref.read(collectionsStoreProvider);
    if (!store.supportsRemoteFavorites) return;
    final offline =
        _isOffline || ref.read(appDependenciesProvider).networkPolicy.isOffline;
    if (offline) {
      _showBookmarkToast(message: '离线时暂不可更改 4D4Y 远端收藏');
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    setState(() => _favoriteBusy = true);
    try {
      if (currentlyFavorited) {
        await store.removeFavoriteThread(
          widget.selection.threadId,
          isOffline: offline,
        );
        if (mounted) {
          _showBookmarkToast(
            message: '已取消 4D4Y 主题收藏',
            secondaryLabel: '撤销',
            onSecondary: () {
              unawaited(_toggleThreadFavoriteRemote(false));
            },
          );
        }
      } else {
        final lastPost = _allPosts.lastOrNull;
        await store.addFavoriteThread(
          threadId: widget.selection.threadId,
          title: _title,
          boardId: _boardId,
          boardName: ref.read(boardCatalogProvider).label(_boardId),
          replyCount:
              widget.selection.replyCount ??
              (_allPosts.length - 1).clamp(0, 999999),
          lastPostAt: lastPost?.postedAt,
          lastPoster: lastPost?.authorName,
          isOffline: offline,
        );
        if (mounted) {
          _showBookmarkToast(message: '已收藏此主题（已同步至 4D4Y）');
        }
      }
    } catch (e) {
      if (mounted) {
        final msg = e is ForumException ? e.message : '操作主题收藏失败，请稍后重试';
        _showBookmarkToast(message: msg);
      }
    } finally {
      if (mounted) setState(() => _favoriteBusy = false);
    }
  }

  int _pageNumberForPost(String? postId) =>
      _index.pageByPostId[postId] ?? _minLoadedPage;

  Future<void> _handlePostBookmarkTap(Post post, {Rect? anchorRect}) async {
    final store = ref.read(collectionsStoreProvider);
    final existing = _threadNotesByPostId[post.id];
    final floorText = post.floor != null ? '#${post.floor}' : '该楼';

    if (existing == null || !existing.explicitBookmark) {
      // Unsaved or implicit-only snapshot -> instant <1s explicit bookmark persist.
      unawaited(HapticFeedback.selectionClick());
      final wasImplicit = existing != null && !existing.explicitBookmark;
      final saved = await store.savePostNote(
        threadId: widget.selection.threadId,
        threadTitle: _title,
        boardId: _boardId,
        boardName: ref.read(boardCatalogProvider).label(_boardId),
        post: post,
        page: _pageNumberForPost(post.id),
        isOp:
            post.floor == 1 ||
            (_opAuthorId != null && post.authorId == _opAuthorId),
        explicitBookmark: true,
      );
      if (!mounted) return;
      _showBookmarkToast(
        message: '已存 $floorText 为本机快照',
        primaryLabel: '+ 写批注',
        onPrimary: () {
          setState(() => _bookmarkToast = null);
          unawaited(
            _openPostNoteEditor(
              saved,
              showDeleteGuardrail: false,
              anchorRect: anchorRect,
            ),
          );
        },
        secondaryLabel: '撤销',
        onSecondary: () {
          setState(() => _bookmarkToast = null);
          if (wasImplicit) {
            unawaited(store.setExplicitBookmark(saved.postId, false));
          } else {
            unawaited(store.deletePostNote(saved.postId));
          }
        },
      );
      return;
    }

    // Already explicitly bookmarked: open anchored popover / adaptive sheet.
    await _openPostNoteEditor(
      existing,
      showDeleteGuardrail: true,
      anchorRect: anchorRect,
    );
  }

  Future<void> _openPostNoteEditor(
    LocalPostNote note, {
    required bool showDeleteGuardrail,
    Rect? anchorRect,
  }) async {
    final store = ref.read(collectionsStoreProvider);
    final floorText = note.floor != null ? '#${note.floor}' : '该楼';
    final postHighlights =
        _highlightsByPostId[note.postId] ?? const <LocalPostHighlight>[];
    await showPostNoteEditorSheet(
      context: context,
      store: store,
      note: note,
      showDeleteGuardrail: showDeleteGuardrail,
      highlightCount: postHighlights.length,
      anchorRect: anchorRect,
      onSaved: (savedText) {
        if (!mounted) return;
        _showBookmarkToast(
          message: savedText.isEmpty
              ? '已清空 $floorText 批注（保留快照）'
              : '已保存 $floorText 批注',
        );
      },
      onUnbookmarkedKeepingHighlights: () {
        if (!mounted) return;
        _showBookmarkToast(
          message: '已取消 $floorText 整楼书签（保留 ${postHighlights.length} 条划线）',
          secondaryLabel: '撤销',
          onSecondary: () {
            setState(() => _bookmarkToast = null);
            unawaited(store.setExplicitBookmark(note.postId, true));
          },
        );
      },
      onDeletedWithUndo: () {
        if (!mounted) return;
        _showBookmarkToast(
          message: note.hasNote ? '已移除 $floorText 快照与批注' : '已取消 $floorText 收楼',
          secondaryLabel: '撤销',
          onSecondary: () {
            setState(() => _bookmarkToast = null);
            unawaited(store.restorePostNote(note));
          },
        );
      },
    );
  }

  Future<void> _removePostBookmarkWithUndo(Post post) async {
    final store = ref.read(collectionsStoreProvider);
    final existing = _threadNotesByPostId[post.id];
    if (existing == null) return;
    final floorText = post.floor != null ? '#${post.floor}' : '该楼';
    final postHighlights =
        _highlightsByPostId[post.id] ?? const <LocalPostHighlight>[];
    unawaited(HapticFeedback.selectionClick());
    // Never silently drop sentence highlights when toggling off whole-floor bookmark.
    if (postHighlights.isNotEmpty) {
      await store.setExplicitBookmark(post.id, false);
      if (!mounted) return;
      _showBookmarkToast(
        message: '已取消 $floorText 整楼书签（保留 ${postHighlights.length} 条划线）',
        secondaryLabel: '撤销',
        onSecondary: () {
          setState(() => _bookmarkToast = null);
          unawaited(store.setExplicitBookmark(post.id, true));
        },
      );
      return;
    }
    final removed = await store.deletePostNote(post.id);
    if (!mounted || removed == null) return;
    _showBookmarkToast(
      message: removed.hasNote ? '已移除 $floorText 快照与批注' : '已取消 $floorText 收楼',
      secondaryLabel: '撤销',
      onSecondary: () {
        setState(() => _bookmarkToast = null);
        unawaited(store.restorePostNote(removed));
      },
    );
  }

  void _openPostNoteEditorDirect(LocalPostNote note, {Rect? anchorRect}) {
    unawaited(
      _openPostNoteEditor(
        note,
        showDeleteGuardrail: true,
        anchorRect: anchorRect,
      ),
    );
  }

  void _openMinimapUncachedSnapshot(
    LocalPostNote note, {
    String? initialHighlightId,
  }) {
    final targetPage = note.page;
    unawaited(
      showPostNoteSnapshotSheet(
        context: context,
        initialNote: note,
        siblingNotes: _threadNotes,
        initialExpandedHighlightId: initialHighlightId,
        jumpLabelOverride: targetPage != null && targetPage >= 1
            ? '拉取第 $targetPage 页原帖'
            : '定位原楼 ↗',
        onJumpToLivePost: (selected) {
          final intent = ref.read(aiStudioLaunchIntentProvider);
          if (intent?.threadId == selected.threadId &&
              intent?.focusedPostId == selected.postId &&
              intent?.prefilledQuestion != null) {
            widget.onOpenAiQa?.call();
            return;
          }
          if (selected.page != null && selected.page! >= 1) {
            _navigateToPage(PageNumber(selected.page!));
          } else {
            unawaited(
              _loadAnchor(ContainingPost(selected.postId), force: false),
            );
          }
        },
      ),
    );
  }

  void _openThreadNotesInCollections() {
    final intent = CollectionsLaunchIntent(
      initialTabIndex: 1,
      focusThreadId: widget.selection.threadId,
      returnTarget: CollectionsReturnTarget.reader,
    );
    if (widget.onOpenCollections != null) {
      widget.onOpenCollections!(intent);
      return;
    }
    ref.read(collectionsLaunchIntentProvider.notifier).set(intent);
    ref
        .read(meWorkspaceSectionProvider.notifier)
        .set(MeWorkspaceSection.collections);
    ref.read(activeNavTabProvider.notifier).set(2);
    if (!widget.isWide && widget.onBack != null) {
      widget.onBack!();
    }
  }

  @override
  void didUpdateWidget(covariant ThreadReaderPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changedThread =
        oldWidget.selection.threadId != widget.selection.threadId;
    if (widget.selection != oldWidget.selection) _noticeDisplayed = false;
    if (changedThread ||
        oldWidget.selection.readOrigin != widget.selection.readOrigin ||
        oldWidget.selection.locator != widget.selection.locator ||
        oldWidget.selection.openReplies != widget.selection.openReplies ||
        oldWidget.selection.filterAuthorId != widget.selection.filterAuthorId ||
        (widget.selection.openReplies &&
            oldWidget.selection != widget.selection)) {
      if (changedThread || widget.selection.openReplies) {
        _entrySnapshot = null;
        _entryProgress = _readingRepository.loadReadProgress(
          widget.selection.threadId,
        );
      }
      _readFlushDebounce?.cancel();
      unawaited(
        _flushReadProgress(selection: oldWidget.selection, pauseSession: true),
      );
      _replyLandingError = null;
      _prefetcher.cancelScope('thread:${oldWidget.selection.threadId}');
      _title = widget.selection.initialTitle ?? '加载中…';
      _boardId = widget.selection.boardId ?? '';
      _typeLabel = null;
      if (changedThread) {
        _minimapPrefetchCancel?.cancel();
        _minimapPrefetchCancel = null;
        _minimapCachedPages.clear();
        _minimapSnapshot = null;
        _minimapRevision++;
        _minimapViewport.value = (start: 0.0, end: 0.1, currentPage: 1);
        _opAuthorId = null;
        _minimapOutline.reset();
        _minimapAnalysis.invalidate();
        unawaited(_readCachedOriginalPoster());
      }
      unawaited(_videoCoordinator.stop());
      _postKeys.clear();
      _lastVisiblePostId = null;
      _lastVisibleSortKey = null;
      _readingPosition.value = (progress: 0, floor: null);
      _chrome.value = (showTitle: false, hidden: false);
      _lastScrollPixels = 0;
      _filterOrigin = null;
      _filterAuthorId = widget.selection.filterAuthorId;
      _filterAuthorName = null;
      _filterSavedOnly = false;
      _filterVideoOnly = false;
      _jumpBackTimer?.cancel();
      _jumpBackOrigin = null;
      _bookmarkToastTimer?.cancel();
      _bookmarkToast = null;
      _showReturnToCollections = widget.selection.returnToCollections;
      _showReturnToDaily = widget.selection.returnToDaily;
      _cachedSummary = null;
      _dismissedInlineNudge = false;
      _watchThreadSummary();
      _watchThreadNotes();
      cancelExplanation();
      if (changedThread) {
        _threadHighlights = const [];
        _highlightsByPostId = const {};
        _watchThreadHighlights();
      }
      _expandedHighlightId = null;
      _editingHighlightId = null;
      _quickActionHighlightId = null;
      _minimapColorFocus = null;
      _minimapVideoFocus = false;
      _selectionTracker.clearAll();
      if (changedThread) {
        _findDebounce?.cancel();
        _findBarOpen = false;
        _findCtrl.clear();
        _findQuery = '';
        _findResult = null;
        _findMatchIndex = 0;
      }
      if (changedThread) {
        unawaited(_composerKey.currentState?.flushDraftNow());
      }
      _watchThreadDraft();
      _replyDockMode = widget.selection.openComposerOnEnter
          ? ReplyDockMode.compact
          : ReplyDockMode.resting;
      _pendingReplyTarget = null;
      _pendingReplyMode = ReplyTargetMode.reply;
      _activeReadSegmentStart = null;
      _lastReadingInteraction = null;
      _pendingActiveSeconds = 0;
      unawaited(_loadSelection());
      if (widget.selection.openAiOnEnter && widget.onOpenAiSummary != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _triggerOpenAiOnEnter();
        });
      }
    } else {
      if (widget.selection.openAiOnEnter &&
          !oldWidget.selection.openAiOnEnter &&
          widget.onOpenAiSummary != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _triggerOpenAiOnEnter();
        });
      }
      if (widget.selection.openComposerOnEnter &&
          (!oldWidget.selection.openComposerOnEnter ||
              _replyDockMode == ReplyDockMode.resting ||
              _replyDockMode == ReplyDockMode.minimized)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _openReplyComposer();
        });
      }
    }
  }

  @override
  void dispose() {
    _readFlushDebounce?.cancel();
    _spotlightTimer?.cancel();
    _jumpBackTimer?.cancel();
    _bookmarkToastTimer?.cancel();
    _findDebounce?.cancel();
    unawaited(_imageUpdates?.cancel());
    _findCtrl.dispose();
    _findFocus.dispose();
    unawaited(_summarySub?.cancel());
    unawaited(_threadNotesSub?.cancel());
    unawaited(_threadHighlightsSub?.cancel());
    unawaited(_threadDraftSub?.cancel());
    unawaited(_unattendedReplySub?.cancel());
    unawaited(_favIdsSub?.cancel());
    unawaited(_flushReadProgress(pauseSession: true));
    _readFlusher.unregister(_flushReadProgress);
    _unbindKeyboardHandle();
    _anchorCancel?.cancel();
    _minimapPrefetchCancel?.cancel();
    _minimapOutline.dispose();
    _favoritesWatchTask?.cancel();
    unawaited(_anchorSub?.cancel());
    _prefetcher.cancelScope(_scopeKey);
    _minimapViewport.dispose();
    _videoCacheUnsub?.call();
    _videoCacheUnsub = null;
    _videoMinimapRefreshDebounce?.cancel();
    _minimapScrollPulse.dispose();
    _measuredMobileHeaderHeight.dispose();
    _currentReadingPage.dispose();
    _chrome.dispose();
    _readingPosition.dispose();
    _scrollController.dispose();
    _listController.dispose();
    _videoCoordinator.dispose();
    super.dispose();
  }

  bool _wasCurrent = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = ModalRoute.isCurrentOf(context) ?? true;
    if (!current && _wasCurrent && explanationActive) {
      cancelExplanation();
      displayExplanation(null);
    }
    if (current && !_wasCurrent) {
      _readFlusher.register(
        _flushReadProgress,
        snapshot: _snapshotActiveSelection,
      );
      _bindKeyboardHandle();
    }
    _wasCurrent = current;
  }

  ThreadSelection _snapshotActiveSelection() {
    final postId = _filterOrigin?.postId ?? _lastVisiblePostId;
    return ThreadSelection(
      readOrigin: widget.selection.readOrigin,
      readTopic: widget.selection.readTopic,
      returnToDaily: widget.selection.returnToDaily,
      threadId: widget.selection.threadId,
      locator: postId != null && postId.isNotEmpty
          ? ContainingPost(postId)
          : widget.selection.locator,
      initialTitle: _title.isNotEmpty && _title != '加载中…'
          ? _title
          : widget.selection.initialTitle,
      boardId: _boardId.isNotEmpty ? _boardId : widget.selection.boardId,
      authorName: widget.selection.authorName,
      replyCount: widget.selection.replyCount,
      filterAuthorId: _filterAuthorId,
    );
  }

  void _bindKeyboardHandle() {
    _keyboardHandle.scrollPageDown = () => _scrollByViewportFraction(0.85);
    _keyboardHandle.scrollPageUp = () => _scrollByViewportFraction(-0.85);
    _keyboardHandle.nextFloor = () => _stepFloor(1);
    _keyboardHandle.previousFloor = () => _stepFloor(-1);
    _keyboardHandle.jumpFirstFloor = () => _navigateToPage(const PageNumber(1));
    _keyboardHandle.jumpLastPage = () => _navigateToPage(const LastPage());
    _keyboardHandle.refresh = () => unawaited(
      _loadAnchor(PageNumber(_currentReadingPage.value), force: true),
    );
    _keyboardHandle.openReplyComposer = () {
      if (_supportsPosting) _openReplyComposer();
    };
    _keyboardHandle.handleComposerEscape = _handleComposerEscape;
    _keyboardHandle.handleSelectionHighlightShortcut =
        _handleSelectionHighlightDigitShortcut;
    _keyboardHandle.handleHighlightEscape = _handleHighlightEscape;
    _keyboardHandle.cancelMinimapScrub = () =>
        _minimapKey.currentState?.cancelActiveScrub() ?? false;
    _keyboardHandle.openFindBar = _openFindBar;
    _keyboardHandle.handleFindBarEscape = _handleFindBarEscape;
    _keyboardHandle.handleVideoEscape = _handleVideoEscape;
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
    if (_keyboardHandle.locatePost != locatePost) return;
    _keyboardHandle.scrollPageDown = null;
    _keyboardHandle.scrollPageUp = null;
    _keyboardHandle.nextFloor = null;
    _keyboardHandle.previousFloor = null;
    _keyboardHandle.jumpFirstFloor = null;
    _keyboardHandle.jumpLastPage = null;
    _keyboardHandle.refresh = null;
    _keyboardHandle.openReplyComposer = null;
    _keyboardHandle.handleComposerEscape = null;
    _keyboardHandle.handleSelectionHighlightShortcut = null;
    _keyboardHandle.handleHighlightEscape = null;
    _keyboardHandle.cancelMinimapScrub = null;
    _keyboardHandle.openFindBar = null;
    _keyboardHandle.handleFindBarEscape = null;
    _keyboardHandle.handleVideoEscape = null;
    _keyboardHandle.locatePost = null;
    _keyboardHandle.loadAllPosts = null;
    _keyboardHandle.currentSnapshot = null;
  }

  late final ForumRepository _readingRepository;
  late final ProfileStatsStore _profileStats;
  void _beginReadingSession() {
    final now = _readingRepository.now;
    _activeReadSegmentStart = now;
    _lastReadingInteraction = now;
    _pendingActiveSeconds = 0;
    final siteId = ref.read(forumRepositoryProvider).siteId;
    unawaited(
      ref
          .read(profileStatsStoreProvider)
          .recordReadingActivity(siteId: siteId, at: now, openedDelta: 1)
          .catchError((Object _) {}),
    );
  }

  void _touchReadingInteraction() {
    if (_allPosts.isEmpty) return;
    final now = _readingRepository.now;
    final start = _activeReadSegmentStart;
    final last = _lastReadingInteraction;
    if (start != null && last != null) {
      if (now.difference(last) > _readingIdleTimeout) {
        final cappedEnd = last.add(_readingIdleTimeout);
        final elapsed = cappedEnd.difference(start).inSeconds;
        if (elapsed > 0) _pendingActiveSeconds += elapsed;
        _activeReadSegmentStart = now;
      }
    } else {
      _activeReadSegmentStart = now;
    }
    _lastReadingInteraction = now;
  }

  int _consumeActiveReadingSeconds({bool pauseSession = false}) {
    final now = _readingRepository.now;
    final start = _activeReadSegmentStart;
    final last = _lastReadingInteraction;
    var total = _pendingActiveSeconds;
    var remainder = 0;
    if (start != null && last != null) {
      final cap = last.add(_readingIdleTimeout);
      final effectiveEnd = now.isAfter(cap) ? cap : now;
      final elapsedMs = effectiveEnd.difference(start).inMilliseconds;
      if (elapsedMs >= 1000) {
        total += elapsedMs ~/ 1000;
        remainder = elapsedMs % 1000;
      } else if (pauseSession && elapsedMs > 0 && total == 0) {
        // Record sub-second explicit visits as 1s on exit/pause so <15s bounce
        // detection distinguishes them from legacy untracked (0s) rows.
        total = 1;
      } else if (elapsedMs > 0) {
        remainder = elapsedMs;
      }
    }
    _pendingActiveSeconds = 0;
    if (pauseSession) {
      _activeReadSegmentStart = null;
      _lastReadingInteraction = null;
    } else {
      _activeReadSegmentStart = now.subtract(Duration(milliseconds: remainder));
    }
    return total.clamp(0, 7200);
  }

  void _openAuthorDossier(Post post) {
    if (post.authorId.isEmpty || post.authorId == '0') return;
    _touchReadingInteraction();
    final floorsCount = _allPosts
        .where((p) => p.authorId == post.authorId)
        .length;
    unawaited(
      showMemberDossier(
        context,
        userId: post.authorId,
        username: post.authorName,
        initialPreview: post.authorPreview,
        onOpenTopics: widget.onOpenMemberTopics,
        floorsInCurrentThread: floorsCount > 0 ? floorsCount : null,
        onFilterOnlyAuthor: () =>
            _setAuthorFilter(post.authorId, name: post.authorName),
        onOpenThread: (selection) {
          if (selection.threadId == widget.selection.threadId &&
              selection.locator is ContainingPost) {
            final pid = (selection.locator as ContainingPost).postId;
            unawaited(locatePost(pid, isAiCitation: selection.spotlightIsAi));
            return;
          }
          widget.onOpenThread?.call(selection);
        },
        onOpenSettings: () {
          ref
              .read(meWorkspaceSectionProvider.notifier)
              .set(MeWorkspaceSection.ai);
          ref.read(activeNavTabProvider.notifier).set(2);
          if (!widget.isWide && widget.onBack != null) {
            widget.onBack!();
          }
        },
      ),
    );
  }

  Future<void> _selectOpFilter() async {
    if (_opAuthorId == null) {
      final gen = _generation;
      final cancel = _anchorCancel;
      if (_resolvingOp == gen) return;
      _resolvingOp = gen;
      try {
        final first = await _readingRepository
            .watchThreadPage(
              widget.selection.threadId,
              const PageNumber(1),
              scope: _scopeKey,
              cancellation: cancel,
            )
            .first;
        if (!mounted || gen != _generation) return;
        _opAuthorId = _originalPoster(first);
        _cachedIndex = null;
      } catch (_) {
        if (!mounted || gen != _generation) return;
      } finally {
        if (_resolvingOp == gen) _resolvingOp = null;
      }
      if (_opAuthorId == null) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('暂时无法确认楼主，请稍后重试')));
        }
        return;
      }
    }
    _setAuthorFilter(_opAuthorId);
  }

  void _captureFilterOriginIfNeeded() {
    if (_filterOrigin == null &&
        _listController.isAttached &&
        _scrollController.hasClients) {
      final index = _listController.visibleRange?.$1;
      final posts = _visiblePosts;
      if (index != null && index >= 0 && index < posts.length) {
        final post = posts[index];
        _filterOrigin = (
          postId: post.id,
          sortKey: post.sortKey,
          inset: _floorInset(post.id),
        );
      }
    }
  }

  void _restoreFilterOriginIfCleared() {
    final origin = _filterOrigin;
    if (_hasActiveViewFilter || origin == null) return;
    bool restoring() =>
        mounted && !_hasActiveViewFilter && _filterOrigin == origin;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!restoring()) return;
      final index = _allPosts.indexWhere((post) => post.id == origin.postId);
      if (index >= 0 &&
          _listController.isAttached &&
          _scrollController.hasClients) {
        _listController.jumpToItem(
          index: index,
          scrollController: _scrollController,
          alignment: 0,
          rect: Rect.fromLTWH(0, origin.inset, 1, 1),
        );
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!restoring()) return;
        _filterOrigin = null;
        if (_listController.isAttached) _updateReadingPosition();
      });
      WidgetsBinding.instance.scheduleFrame();
    });
  }

  void _clearViewFilter() {
    if (!_hasActiveViewFilter) return;
    setState(() {
      _filterAuthorId = null;
      _filterAuthorName = null;
      _filterSavedOnly = false;
      _filterVideoOnly = false;
    });
    _restoreFilterOriginIfCleared();
  }

  void _setSavedOnlyFilter(bool enabled) {
    if (_filterSavedOnly == enabled &&
        !_filterVideoOnly &&
        _filterAuthorId == null) {
      return;
    }
    _captureFilterOriginIfNeeded();
    setState(() {
      _filterSavedOnly = enabled;
      if (enabled) {
        _filterVideoOnly = false;
        _filterAuthorId = null;
        _filterAuthorName = null;
      }
    });
    if (!enabled) _restoreFilterOriginIfCleared();
  }

  void _setVideoOnlyFilter(bool enabled) {
    if (_filterVideoOnly == enabled &&
        !_filterSavedOnly &&
        _filterAuthorId == null) {
      return;
    }
    _captureFilterOriginIfNeeded();
    setState(() {
      _filterVideoOnly = enabled;
      if (enabled) {
        _filterSavedOnly = false;
        _filterAuthorId = null;
        _filterAuthorName = null;
        _minimapVideoFocus = false;
      }
    });
    if (!enabled) _restoreFilterOriginIfCleared();
  }

  void _setAuthorFilter(String? id, {String? name}) {
    if (_filterAuthorId == id && !_filterSavedOnly && !_filterVideoOnly) return;
    _captureFilterOriginIfNeeded();
    setState(() {
      _filterSavedOnly = false;
      _filterVideoOnly = false;
      _filterAuthorId = id;
      _filterAuthorName = name;
    });
    _restoreFilterOriginIfCleared();
  }

  Future<void> _loadUncachedNoteLivePage(LocalPostNote note) async {
    final offline =
        _isOffline || ref.read(appDependenciesProvider).networkPolicy.isOffline;
    if (offline) {
      _showBookmarkToast(message: '当前离线，已保留第 ${note.page ?? '?'} 页本机快照供阅读');
      return;
    }
    final targetPage = note.page;
    if (targetPage != null && targetPage >= 1) {
      await _loadAnchor(
        PageNumber(targetPage),
        force: false,
        navigate: false,
        highlightPostId: note.postId,
        highlightIsAi: false,
      );
    } else {
      await _loadAnchor(
        ContainingPost(note.postId),
        force: false,
        navigate: false,
        highlightPostId: note.postId,
        highlightIsAi: false,
      );
    }
  }

  Future<void> _showViewFilterMenu(BuildContext context) async {
    final profile = DejavuLayoutProfile.of(context);
    final isWide =
        profile.usesMasterDetail && !profile.prefersFullscreenCompactModals;
    final anchorRect = editorialAnchorRectFromContext(
      _viewFilterButtonKey.currentContext,
    );
    final totalLoadedCount = _allPosts.length;
    final savedCount = _threadNotes.length;
    final videoFloorCount = _loadedVideoPostCount;
    final minimapVideoFloorCount =
        _minimapSnapshot?.videoPostCount ?? videoFloorCount;
    final currentMode = _viewFilterMode;
    final customAuthorId = currentMode == _ReaderViewFilterMode.author
        ? _filterAuthorId
        : null;
    final customAuthorName = _filterAuthorName ?? 'TA';
    Widget buildBody(VoidCallback close) {
      final tokens = DejavuThemeTokens.of(context);
      final type = DejavuTypography.of(context);
      Widget buildOption({
        required Key key,
        required IconData icon,
        required String label,
        required String? countText,
        required bool selected,
        required bool enabled,
        required VoidCallback onTap,
      }) {
        return InkWell(
          key: key,
          onTap: enabled
              ? () {
                  unawaited(HapticFeedback.selectionClick());
                  close();
                  onTap();
                }
              : null,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          child: Opacity(
            opacity: enabled ? 1.0 : 0.45,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: selected ? tokens.accentPrimarySoft : Colors.transparent,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    icon,
                    size: 14.5,
                    color: selected
                        ? tokens.accentPrimary
                        : tokens.inkSecondary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.uiLabel.copyWith(
                        fontSize: 13,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: selected
                            ? tokens.accentPrimary
                            : tokens.inkPrimary,
                      ),
                    ),
                  ),
                  if (countText != null) ...<Widget>[
                    const SizedBox(width: 8),
                    Text(
                      countText,
                      style: type.metaMono.copyWith(
                        fontSize: 11.5,
                        color: selected
                            ? tokens.accentPrimary
                            : tokens.inkMuted,
                      ),
                    ),
                  ],
                  if (selected) ...<Widget>[
                    const SizedBox(width: 6),
                    Icon(
                      FLucideIcons.check,
                      size: 14,
                      color: tokens.accentPrimary,
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      }

      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          buildOption(
            key: const Key('reader_view_filter_option_all'),
            icon: FLucideIcons.layers,
            label: '全部楼层',
            countText: totalLoadedCount > 0 ? '$totalLoadedCount' : null,
            selected: currentMode == _ReaderViewFilterMode.all,
            enabled: true,
            onTap: _clearViewFilter,
          ),
          const SizedBox(height: 2),
          buildOption(
            key: const Key('reader_view_filter_option_op'),
            icon: FLucideIcons.userCheck,
            label: '只看楼主',
            countText: _opAuthorId != null ? '${_index.opPosts.length}' : null,
            selected: currentMode == _ReaderViewFilterMode.op,
            enabled: _allPosts.isNotEmpty || _opAuthorId != null,
            onTap: () => unawaited(_selectOpFilter()),
          ),
          const SizedBox(height: 2),
          buildOption(
            key: const Key('reader_view_filter_option_saved'),
            icon: FLucideIcons.bookmark,
            label: '仅看收藏楼层',
            countText: savedCount > 0 ? '$savedCount' : '0 · 暂无收楼',
            selected: currentMode == _ReaderViewFilterMode.saved,
            enabled:
                savedCount > 0 || currentMode == _ReaderViewFilterMode.saved,
            onTap: () => _setSavedOnlyFilter(true),
          ),
          const SizedBox(height: 2),
          buildOption(
            key: const Key('reader_view_filter_option_video'),
            icon: FLucideIcons.play,
            label: '仅看视频楼层',
            countText: videoFloorCount > 0 ? '$videoFloorCount' : '0 · 暂无视频',
            selected: currentMode == _ReaderViewFilterMode.video,
            enabled:
                videoFloorCount > 0 ||
                currentMode == _ReaderViewFilterMode.video,
            onTap: () => _setVideoOnlyFilter(true),
          ),
          if (_threadNotes.isNotEmpty ||
              minimapVideoFloorCount > 0) ...<Widget>[
            const SizedBox(height: 2),
            buildOption(
              key: const Key('reader_view_filter_option_directory'),
              icon: FLucideIcons.list,
              label: _threadNotes.isEmpty
                  ? '按视频聚焦（微图）'
                  : (_threadHighlights.isNotEmpty ? '本帖划线与书签目录' : '本帖书签目录'),
              countText: _threadNotes.isEmpty
                  ? '$minimapVideoFloorCount 楼'
                  : (_threadHighlights.isNotEmpty
                        ? '${_threadHighlights.length} 划'
                        : '$savedCount'),
              selected: _threadNotes.isEmpty && _minimapVideoFocus,
              enabled: true,
              onTap: () {
                if (_threadNotes.isEmpty) {
                  setState(() {
                    _minimapVideoFocus = !_minimapVideoFocus;
                    _minimapRevision++;
                  });
                } else {
                  _minimapKey.currentState?.openBookmarkDirectory();
                }
              },
            ),
          ],
          if (customAuthorId != null) ...<Widget>[
            const SizedBox(height: 2),
            buildOption(
              key: const Key('reader_view_filter_option_author'),
              icon: FLucideIcons.user,
              label: '只看 $customAuthorName',
              countText: '${_visiblePosts.length}',
              selected: true,
              enabled: true,
              onTap: () =>
                  _setAuthorFilter(customAuthorId, name: _filterAuthorName),
            ),
          ],
        ],
      );
    }

    if (isWide) {
      await showEditorialAnchoredPopover<void>(
        context: context,
        anchorRect: anchorRect,
        width: 246,
        margin: 12,
        gap: 6,
        align: EditorialPopoverHorizontalAlign.right,
        barrierLabel: '关闭视角筛选',
        surfaceKey: const Key('reader_view_filter_popover'),
        padding: const EdgeInsets.all(6),
        builder: (popCtx, close) => buildBody(close),
      );
      return;
    }

    await showEditorialAdaptiveSheet<void>(
      context: context,
      builder: (sheetCtx, _) => EditorialSheetContainer(
        title: '正文阅读视角',
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
        child: Material(
          type: MaterialType.transparency,
          child: buildBody(() => Navigator.of(sheetCtx).pop()),
        ),
      ),
    );
  }

  Future<void> _flushReadProgress({
    ThreadSelection? selection,
    bool pauseSession = false,
  }) async {
    if (_checkingReplies ||
        _showRefreshedReplies != null ||
        _replyLandingError != null) {
      return;
    }
    final target = selection ?? widget.selection;
    final postId = _filterOrigin?.postId ?? _lastVisiblePostId;
    final posts = _allPosts;
    final effectivePost = postId ?? (posts.isNotEmpty ? posts.first.id : null);
    final effectiveSortKey =
        _filterOrigin?.sortKey ??
        _lastVisibleSortKey ??
        (posts.isNotEmpty ? posts.first.sortKey : null);
    if (_awaitingAnchorLayout && !pauseSession) return;
    final activeSeconds = _consumeActiveReadingSeconds(
      pauseSession: pauseSession,
    );
    if (activeSeconds > 0) {
      try {
        await _profileStats.recordReadingActivity(
          siteId: _readingRepository.siteId,
          activeSecondsDelta: activeSeconds,
        );
      } catch (_) {}
    }
    if (effectivePost == null) {
      if (activeSeconds > 0) {
        try {
          await _readingRepository.saveReadProgress(
            threadId: target.threadId,
            origin: target.readOrigin,
            topic: target.readTopic,
            lastReadReplyCount: target.replyCount,
            activeSecondsDelta: activeSeconds,
          );
        } catch (_) {}
      }
      return;
    }
    try {
      await _readingRepository.saveReadProgress(
        threadId: target.threadId,
        origin: target.readOrigin,
        topic: target.readTopic,
        lastReadPostId: effectivePost,
        lastReadSortKey: effectiveSortKey,
        lastReadReplyCount: target.replyCount,
        activeSecondsDelta: activeSeconds,
      );
    } catch (_) {}
  }

  void _navigateToPage(PageLocator locator) {
    unawaited(_loadAnchor(locator, force: locator is LastPage, navigate: true));
  }

  Future<void> _loadSelection({bool force = false}) {
    final loc = widget.selection.locator;
    final spotlightPid =
        widget.selection.spotlightOnEnter && loc is ContainingPost
        ? loc.postId
        : null;
    return _loadAnchor(
      loc,
      force: force,
      openReplies: widget.selection.openReplies,
      highlightPostId: spotlightPid,
      highlightIsAi: widget.selection.spotlightIsAi,
    );
  }

  Stream<_AnchorPage> _replyAnchors(
    ForumRepository repo,
    String threadId,
    LlmCancelToken cancel, {
    required bool force,
    required bool preview,
  }) async* {
    if (preview) {
      final cached = await repo.loadCachedReplyTail(threadId);
      if (cancel.isCancelled) return;
      if (cached != null) {
        yield (
          page: cached,
          replyPostId: cached.posts.lastWhere((post) => !post.isDeleted).id,
          preview: true,
          refreshError: null,
        );
      }
    }
    if (cancel.isCancelled) return;
    try {
      final landing = await repo.resolveReplyLanding(
        threadId,
        entry: _entrySnapshot,
        force: force,
        refreshTail: true,
        scope: '$_scopeKey:replies',
        cancellation: cancel,
      );
      if (!cancel.isCancelled) {
        yield (
          page: landing.page,
          replyPostId: landing.postId,
          preview: false,
          refreshError: landing.refreshError,
        );
      }
    } on RequestCancelledException {
      if (!cancel.isCancelled) rethrow;
    }
  }

  Future<void> _loadAnchor(
    PageLocator locator, {
    required bool force,
    bool navigate = false,
    bool openReplies = false,
    String? highlightPostId,
    bool highlightIsAi = false,
    double? restoreInset,
    double? withinPostFraction,
  }) async {
    final gen = ++_generation;
    _awaitingAnchorLayout = false;
    _anchorCancel?.cancel();
    unawaited(_anchorSub?.cancel());
    _prefetcher.cancelScope(_scopeKey);

    final hadContent = _loadedPages.isNotEmpty;
    setState(() {
      _loadingPages.clear();
      _positioningReply = false;
      _checkingReplies = openReplies;
      _movedFromPreview = false;
      _showRefreshedReplies = null;
      if (navigate || !force) {
        _replyLandingOffset = null;
        _replyLandingPostId = null;
      }
      if (!force && !navigate) {
        _loadedPages.clear();
        _cachedIndex = null;
        _totalPages = 1;
        _currentReadingPage.value = 1;
        _initialLoading = true;
      }
      if (openReplies && !hadContent) _initialLoading = true;
      _errorMessage = null;
      _isOffline = false;
    });

    // Capture before the first page can save its top floor. A missing local
    // checkpoint must not prevent the forum page from opening.
    ReadProgress? entry;
    try {
      entry = await _entryProgress;
    } catch (_) {}
    if (!mounted || gen != _generation) return;
    _entrySnapshot ??= entry;
    final repo = ref.read(forumRepositoryProvider);
    _anchorCancel = LlmCancelToken();
    final recoveringFromReplyError = !openReplies && _replyLandingError != null;
    final Stream<_AnchorPage> stream = openReplies
        ? _replyAnchors(
            repo,
            widget.selection.threadId,
            _anchorCancel!,
            force: force,
            preview: !force || !hadContent,
          )
        : repo
              .watchThreadPage(
                widget.selection.threadId,
                locator,
                force: force || recoveringFromReplyError,
                scope: _scopeKey,
                cancellation: _anchorCancel,
              )
              .map(
                (page) => (
                  page: page,
                  replyPostId: null,
                  preview: false,
                  refreshError: null,
                ),
              );

    var firstEmission = true;
    int? landingPage;
    var alignmentRevision = 0;
    void present(_AnchorPage anchor) {
      if (!mounted || gen != _generation) return;
      final page = anchor.page;
      final replyPostId = anchor.replyPostId;
      final land =
          openReplies ||
          (navigate &&
              (firstEmission ||
                  (locator is LastPage &&
                      landingPage != page.page &&
                      _lastVisiblePostId ==
                          _loadedPages[landingPage]?.firstOrNull?.id)));
      if (land) landingPage = page.page;
      setState(() {
        if (land) {
          _loadedPages.clear();
          _loadingPages.clear();
          _filterOrigin = null;
          _filterAuthorId = null;
          _filterAuthorName = null;
          if (openReplies) {
            _filterVideoOnly = false;
            _filterSavedOnly = false;
          }
        }
        _initialLoading = false;
        if (page.title.isNotEmpty) _title = page.title;
        if (page.boardId != null && page.boardId!.isNotEmpty) {
          _boardId = page.boardId!;
        }
        if (page.typeLabel != null) _typeLabel = page.typeLabel;
        _totalPages = page.totalPages < 1 ? 1 : page.totalPages;
        _storePage(page);
        _errorMessage = anchor.refreshError?.message;
        _isOffline = anchor.refreshError is NetworkException;
        if (openReplies) {
          _checkingReplies = anchor.preview;
          _showRefreshedReplies = null;
          _replyLandingError = anchor.refreshError;
          _replyLandingOffset = null;
          _replyLandingPostId = replyPostId;
          _positioningReply = true;
        }
      });
      _syncDiagnosticContext();

      // Reply navigation just checked the boundary. Avoid a speculative
      // request for a potentially unrelated next page until scrolling.
      if (!openReplies && page.page < _totalPages) {
        unawaited(
          _prefetcher.prefetchThreadPage(
            widget.selection.threadId,
            PageNumber(page.page + 1),
            scope: _scopeKey,
          ),
        );
      }

      if (!_noticeDisplayed &&
          !anchor.preview &&
          page.posts.isNotEmpty &&
          repo.adapter is InboxForumAdapter) {
        final threadId = widget.selection.threadId;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted ||
              gen != _generation ||
              _noticeDisplayed ||
              widget.selection.threadId != threadId ||
              ModalRoute.of(context)?.isCurrent == false) {
            return;
          }
          _noticeDisplayed = true;
          unawaited(ref.read(inboxProvider).threadDisplayed(threadId));
        });
      }
      if (_activeReadSegmentStart == null && page.posts.isNotEmpty) {
        _beginReadingSession();
      }
      if (firstEmission || land) {
        if (firstEmission) {
          // The page is on screen: the full-thread read may follow, idle.
          _maybeScheduleMinimapOutline();
        }
        firstEmission = false;
        final targetId =
            replyPostId ??
            highlightPostId ??
            (locator is ContainingPost
                ? locator.postId
                : land
                ? page.posts.firstOrNull?.id
                : null);
        if (targetId != null) {
          _awaitingAnchorLayout = true;
          final revision = ++alignmentRevision;
          bool retired() =>
              !mounted || gen != _generation || revision != alignmentRevision;
          void positionAnchor(Duration _, [int attempts = 0]) {
            if (retired()) return;
            if (replyPostId != null && attempts < 4) {
              if (_positionReplyLanding(replyPostId)) {
                WidgetsBinding.instance.addPostFrameCallback(
                  (time) => positionAnchor(time, attempts + 1),
                );
                WidgetsBinding.instance.scheduleFrame();
                return;
              }
            } else {
              // A bookmark records the first visible floor. Leaving space
              // above it would make the previous floor the next bookmark.
              _jumpToLoadedPost(
                targetId,
                alignment:
                    highlightPostId == null ||
                        restoreInset != null ||
                        withinPostFraction != null
                    ? 0
                    : 0.08,
                inset: restoreInset,
              );
            }
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (retired()) return;
              if (withinPostFraction != null && withinPostFraction > 0.0) {
                _scrollWithinLoadedPost(targetId, withinPostFraction);
              }
              _awaitingAnchorLayout = false;
              if (replyPostId != null) {
                setState(() => _positioningReply = false);
              }
              if (_listController.isAttached) _updateReadingPosition();
              if (replyPostId != null && !anchor.preview) _scheduleReadFlush();
            });
            WidgetsBinding.instance.scheduleFrame();
            if (!anchor.preview &&
                (replyPostId != null || highlightPostId != null) &&
                (withinPostFraction == null || withinPostFraction <= 0.05)) {
              _triggerSpotlight(targetId, isAi: highlightIsAi);
            }
          }

          WidgetsBinding.instance.addPostFrameCallback(positionAnchor);
        } else if (page.posts.isNotEmpty && (!force || !hadContent)) {
          _lastVisiblePostId = page.posts.first.id;
          _lastVisibleSortKey = page.posts.first.sortKey;
          _currentReadingPage.value = _resolveCurrentReadingPage();
          _readingPosition.value = (
            progress: _readingPosition.value.progress,
            floor: page.posts.first.floor,
          );
          unawaited(_flushReadProgress());
        }
      }
    }

    _anchorSub = stream.listen(
      (anchor) {
        if (!mounted || gen != _generation) return;
        // A reader who has started browsing the preview owns the viewport.
        if (openReplies &&
            !anchor.preview &&
            (_movedFromPreview || _hasActiveViewFilter) &&
            !firstEmission) {
          setState(() {
            _checkingReplies = false;
            _replyLandingError = anchor.refreshError;
            if (anchor.refreshError == null) {
              _showRefreshedReplies = () => present(anchor);
            }
          });
          return;
        }
        present(anchor);
      },
      onError: (Object error) {
        if (!mounted || gen != _generation) return;
        setState(() {
          _initialLoading = false;
          _checkingReplies = false;
          if (openReplies) {
            _replyLandingError = error is ForumException
                ? error
                : const ParseException('加载帖子内容失败');
          }
          _isOffline = error is NetworkException;
          _errorMessage = error is ForumException ? error.message : '加载帖子内容失败';
        });
      },
      onDone: () {
        if (!mounted || gen != _generation || !recoveringFromReplyError) return;
        // SWR may show a cached page before the network request fails. Only a
        // completed refresh releases the bookmark from the offline landing.
        if (firstEmission) return;
        setState(() => _replyLandingError = null);
        _scheduleReadFlush();
      },
      cancelOnError: true,
    );
  }

  /// Returns true when the landing needs one more layout pass.
  bool _positionReplyLanding(String postId) {
    final box = _postKeys[postId]?.currentContext?.findRenderObject();
    if (!_scrollController.hasClients || box is! RenderBox || !box.hasSize) {
      _jumpToLoadedPost(postId, alignment: 0);
      return true;
    }
    final position = _scrollController.position;
    final offset = RenderAbstractViewport.of(
      box,
    ).getOffsetToReveal(box, 0).offset;
    if (!offset.isFinite) return false;
    if (offset > position.maxScrollExtent + 0.5 &&
        offset != _replyLandingOffset) {
      // A short last reply still needs to reach the top of the reading canvas.
      setState(() => _replyLandingOffset = offset);
      return true;
    }
    final target = offset.clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((position.pixels - target).abs() > 0.5) position.jumpTo(target);
    return false;
  }

  /// Appends `maxLoadedPage + 1` smoothly to the bottom of the list.
  Future<void> _loadNextPage() =>
      _loadAdjacentPage(_maxLoadedPage + 1, prepend: false);

  /// Prepends `minLoadedPage - 1` above the current viewport with strict
  /// pixel-compensated anchor locking (`<= 0.5px` drift, max 20 frames).
  Future<void> _loadPreviousPage() =>
      _loadAdjacentPage(_minLoadedPage - 1, prepend: true);

  /// Local-first boundary paging.
  ///
  /// The first SWR emission mounts the cached or prefetched page without a
  /// network round trip. A stale or missing page joins the repository's
  /// single flight, promoting a queued prefetch of the same page instead of
  /// downloading it again. A background revalidation is merged with the
  /// viewport anchored, and its failure keeps the local page on screen.
  Future<void> _loadAdjacentPage(
    int pageNumber, {
    required bool prepend,
  }) async {
    if (pageNumber < 1 ||
        pageNumber > _totalPages ||
        _loadingPages.contains(pageNumber)) {
      return;
    }
    final gen = _generation;
    final threadId = widget.selection.threadId;
    setState(() => _loadingPages.add(pageNumber));
    var shown = false;
    bool retired() => !mounted || gen != _generation;
    try {
      final pages = _readingRepository.watchThreadPage(
        threadId,
        PageNumber(pageNumber),
        scope: _scopeKey,
        cancellation: _anchorCancel,
      );
      await for (final page in pages) {
        if (retired()) return;
        // Appends grow below the reader and never move the viewport. Only a
        // page that sits wholly above the top floor needs anchor correction;
        // correcting an append would also stop an active fling.
        await _mountAdjacentPage(
          page,
          requested: pageNumber,
          keepViewport: prepend || (shown && _isAboveViewport(page)),
          generation: gen,
        );
        if (retired()) return;
        if (!shown && !prepend) _prefetchFollowingPage(page);
        shown = true;
      }
    } catch (_) {
      // A failed revalidation keeps the local page; a miss leaves the pager.
    } finally {
      if (!retired() && _loadingPages.contains(pageNumber)) {
        setState(() => _loadingPages.remove(pageNumber));
      }
    }
  }

  Future<void> _mountAdjacentPage(
    ThreadPage page, {
    required int requested,
    required bool keepViewport,
    required int generation,
  }) async {
    if (!keepViewport) {
      setState(() {
        _loadingPages.remove(requested);
        _storePage(page);
      });
      return;
    }
    // A cache hit can complete between a scroll notification and layout.
    // Sample the floor for the new scroll offset before inserting the page.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || generation != _generation) return;
    final anchor = _captureTopVisibleAnchor();
    final oldMaxExtent = _scrollController.hasClients
        ? _scrollController.position.maxScrollExtent
        : 0.0;
    final oldPixels = _scrollController.hasClients
        ? _scrollController.position.pixels
        : 0.0;

    setState(() {
      _loadingPages.remove(requested);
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
  }

  bool _isAboveViewport(ThreadPage page) {
    final last = page.posts.lastOrNull;
    final index = _listController.isAttached
        ? _listController.visibleRange?.$1
        : null;
    final posts = _visiblePosts;
    if (last == null || index == null || index >= posts.length) return false;
    return posts[index].sortKey > last.sortKey;
  }

  /// Keeps one page of read-ahead while the reader scrolls forward.
  void _prefetchFollowingPage(ThreadPage page) {
    final next = page.page + 1;
    if (next > _totalPages || _loadedPages.containsKey(next)) return;
    unawaited(
      _prefetcher.prefetchThreadPage(
        widget.selection.threadId,
        PageNumber(next),
        scope: _scopeKey,
      ),
    );
  }

  ({String postId, double viewportTop})? _captureTopVisibleAnchor() {
    if (!_listController.isAttached) return null;
    final index = _listController.visibleRange?.$1;
    final posts = _visiblePosts;
    if (index == null || index >= posts.length) return null;
    final post = posts[index];
    final box = _postKeys[post.id]?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    return (postId: post.id, viewportTop: box.localToGlobal(Offset.zero).dy);
  }

  void _stabilizePrependAnchor({
    required String postId,
    required double targetViewportTop,
    required double oldMaxExtent,
    required double oldPixels,
  }) {
    // Never publish the temporary visible range between inserting the page
    // and restoring its anchor. The preceding item can still own the divider
    // above the restored floor when the load-previous control disappears.
    final generation = _generation;
    _awaitingAnchorLayout = true;
    var attempts = 0;
    void finish() {
      _awaitingAnchorLayout = false;
      if (_listController.isAttached) _updateReadingPosition();
    }

    void correctFrame(Duration _) {
      if (!mounted || generation != _generation) return;
      if (!_scrollController.hasClients ||
          (attempts > 0 &&
              _scrollController.position.userScrollDirection !=
                  ScrollDirection.idle)) {
        finish();
        return;
      }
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
          // The masthead can still be expanding by subpixel increments.
          if (residual.abs() < 0.01) {
            finish();
            return;
          }
          final adjusted = (_scrollController.position.pixels + residual).clamp(
            0.0,
            _scrollController.position.maxScrollExtent,
          );
          _scrollController.jumpTo(adjusted);
        }
      }

      if (attempts < 20) {
        WidgetsBinding.instance.addPostFrameCallback(correctFrame);
        WidgetsBinding.instance.scheduleFrame();
      } else {
        finish();
      }
    }

    WidgetsBinding.instance.addPostFrameCallback(correctFrame);
  }

  /// Locates [postId] in loaded pages or sparse-reanchors via [ContainingPost],
  /// records a Jump-Back origin pill when jumping away, and plays the 650ms spotlight pulse.
  ///
  /// When triggered from a specific floor's content (reply ribbon, quote header,
  /// or inline `PostRefInline`), pass [sourcePostId] so the jump-back pill
  /// accurately names that floor instead of whichever floor happens to sit at
  /// the top of the viewport.
  Future<void> locatePost(
    String postId, {
    bool isAiCitation = false,
    double? restoreInset,
    String? sourcePostId,
    int? sourceFloor,
    String? spotlightPostId,
  }) async {
    unawaited(HapticFeedback.selectionClick());

    // Capture origin so reader can effortlessly bounce back to where they were.
    final topPostId = _lastVisiblePostId;
    final originPostId = sourcePostId ?? topPostId;
    if (restoreInset == null &&
        originPostId != null &&
        originPostId != postId) {
      final originFloor = sourcePostId != null
          ? (sourceFloor ?? _index.postsById[sourcePostId]?.floor)
          : _readingPosition.value.floor;
      final useViewportAnchor =
          sourcePostId != null &&
          topPostId != null &&
          topPostId != sourcePostId;
      _jumpBackTimer?.cancel();
      setState(() {
        _jumpBackOrigin = _JumpBackOrigin(
          postId: originPostId,
          floor: originFloor,
          fromAiSummary: isAiCitation,
          inset: math.max(0, _floorInset(originPostId)),
          viewportPostId: useViewportAnchor ? topPostId : null,
          viewportInset: useViewportAnchor
              ? math.max(0, _floorInset(topPostId))
              : null,
        );
        _revealChrome();
      });
      _jumpBackTimer = Timer(const Duration(seconds: 10), () {
        if (mounted) setState(() => _jumpBackOrigin = null);
      });
    }

    // If active view filter would hide the cited floor, switch back to all floors smoothly.
    if (_hasActiveViewFilter) {
      final target = _index.postsById[postId];
      final stillVisible =
          target != null &&
          (_filterSavedOnly
              ? _threadNotesByPostId.containsKey(postId)
              : _filterVideoOnly
              ? _postHasRecognizedVideos(target)
              : target.authorId == _filterAuthorId);
      if (!stillVisible) {
        setState(() {
          _filterOrigin = null;
          _filterAuthorId = null;
          _filterAuthorName = null;
          _filterSavedOnly = false;
          _filterVideoOnly = false;
        });
      }
    }

    final posts = _visiblePosts;
    final idx = posts.indexWhere((p) => p.id == postId);
    if (idx != -1) {
      _jumpToLoadedPost(
        postId,
        animate: true,
        alignment: restoreInset == null ? 0.08 : 0,
        inset: restoreInset,
      );
      _triggerSpotlight(spotlightPostId ?? postId, isAi: isAiCitation);
      return;
    }
    await _loadAnchor(
      ContainingPost(postId),
      force: false,
      highlightPostId: postId,
      highlightIsAi: isAiCitation,
      restoreInset: restoreInset,
    );
  }

  Future<void> _returnToJumpBackOrigin() async {
    final origin = _jumpBackOrigin;
    if (origin == null) return;
    _jumpBackTimer?.cancel();
    setState(() => _jumpBackOrigin = null);
    final viewportPostId = origin.viewportPostId;
    final viewportInset = origin.viewportInset;
    if (viewportPostId != null &&
        viewportInset != null &&
        _visiblePosts.any((p) => p.id == viewportPostId)) {
      await locatePost(
        viewportPostId,
        restoreInset: viewportInset,
        spotlightPostId: origin.postId,
      );
      return;
    }
    await locatePost(origin.postId, restoreInset: origin.inset);
  }

  double _floorInset(String postId) {
    final box = _postKeys[postId]?.currentContext?.findRenderObject();
    if (!_scrollController.hasClients ||
        box is! RenderBox ||
        !box.attached ||
        !box.hasSize) {
      return 0;
    }
    return _scrollController.offset -
        RenderAbstractViewport.of(box).getOffsetToReveal(box, 0).offset;
  }

  /// Loads every page of the current thread for full-thread AI Summary.
  Future<({String title, String boardId, List<Post> posts})> loadAllPosts({
    LlmCancelToken? cancelToken,
    void Function(int, int)? onPage,
  }) async {
    final threadId = widget.selection.threadId;
    final repo = ref.read(forumRepositoryProvider);
    for (var p = 1; p <= _totalPages; p++) {
      cancelToken?.check();
      onPage?.call(p, _totalPages);
      if (_loadedPages.containsKey(p) && p != _totalPages) continue;
      final page = await repo.loadThreadPage(
        threadId,
        PageNumber(p),
        cancellation: cancelToken,
        scope: _scopeKey,
        allowStale: true,
      );
      cancelToken?.check();
      if (!mounted || widget.selection.threadId != threadId) {
        throw const LlmCancelledException();
      }
      if (page.page != p && p <= page.totalPages) {
        throw ParseException('未能取得第 $p 页');
      }
      setState(() {
        _loadedPages.removeWhere((n, _) => n > page.totalPages);
        _totalPages = page.totalPages;
        _storePage(page);
      });
    }
    return (title: _title, boardId: _boardId, posts: List.of(_allPosts));
  }

  void _jumpToLoadedPost(
    String postId, {
    bool animate = false,
    double alignment = 0.08,
    double? inset,
  }) {
    final posts = _visiblePosts;
    final index = posts.indexWhere((p) => p.id == postId);
    if (index == -1 || !_listController.isAttached) return;

    void performJump() {
      if (!mounted || !_listController.isAttached) return;
      final currentPosts = _visiblePosts;
      final idx = currentPosts.indexWhere((p) => p.id == postId);
      if (idx == -1) return;
      final rect = inset == null ? null : Rect.fromLTWH(0, inset, 1, 1);
      if (animate) {
        _listController.animateToItem(
          index: idx,
          scrollController: _scrollController,
          alignment: alignment,
          rect: rect,
          duration: (_) => DejavuMotion.standard(context),
          curve: (_) => DejavuMotion.standardCurve,
        );
      } else {
        _listController.jumpToItem(
          index: idx,
          scrollController: _scrollController,
          alignment: alignment,
          rect: rect,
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

  void _revealChrome() {
    _chrome.value = (showTitle: _chrome.value.showTitle, hidden: false);
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    _touchReadingInteraction();
    final pos = _scrollController.position;
    final autoHideChrome =
        !widget.isWide || DejavuLayoutProfile.of(context).isPhoneLandscape;
    if (autoHideChrome && pos.userScrollDirection != ScrollDirection.idle) {
      _minimapScrollPulse.value++;
    }
    _syncMinimapViewport();

    // Crossing a folio does not necessarily change the sliver's visible range.
    if (_watchPageDivider) _scheduleReadingPositionUpdate();
    _syncMasthead(
      pos.pixels,
      userScroll:
          autoHideChrome && pos.userScrollDirection != ScrollDirection.idle,
    );

    if (_checkingReplies && !_awaitingAnchorLayout) {
      _movedFromPreview = true;
    }
    if (_checkingReplies || (_positioningReply && _awaitingAnchorLayout)) {
      return;
    }

    // Bidirectional auto-pagination within 200px of edges.
    // Prepending samples the current layout. During a restore that layout
    // still belongs to the initial page position until the jump is painted.
    if (!_awaitingAnchorLayout && pos.pixels <= 200 && _minLoadedPage > 1) {
      unawaited(_loadPreviousPage());
    }
    if (pos.maxScrollExtent - pos.pixels <= 200 &&
        _maxLoadedPage < _totalPages) {
      unawaited(_loadNextPage());
    }
  }

  void _syncMasthead(double pixels, {required bool userScroll}) {
    var hidden = _chrome.value.hidden;
    final delta = pixels - _lastScrollPixels;
    // Layout corrections, floor steps and citations must not hide the controls.
    if (pixels <= 16) {
      hidden = false;
      _lastScrollPixels = pixels;
    } else if (!userScroll) {
      _lastScrollPixels = pixels;
    } else if (delta > 40 && pixels > 96) {
      hidden = true;
      _lastScrollPixels = pixels;
    } else if (delta < -14) {
      hidden = false;
      _lastScrollPixels = pixels;
    }
    _chrome.value = (showTitle: pixels > 130, hidden: hidden);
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

  // The folio belongs to the following page but is laid out at the end
  // of the preceding sliver item to preserve the sticky header handoff.
  bool _atPageDivider(GlobalKey key) {
    final box = key.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    final viewport = RenderAbstractViewport.maybeOf(box);
    return viewport != null &&
        box.localToGlobal(Offset.zero, ancestor: viewport).dy <= 0.5;
  }

  void _updateReadingPosition() {
    if (_awaitingAnchorLayout) return;
    final visibleRange = _listController.visibleRange;
    final posts = _visiblePosts;
    _watchPageDivider = false;
    if (visibleRange != null && posts.isNotEmpty) {
      var firstIdx = visibleRange.$1.clamp(0, posts.length - 1);
      final followingIdx = firstIdx + 1;
      if (followingIdx < posts.length && followingIdx <= visibleRange.$2) {
        final nextId = posts[followingIdx].id;
        final divider = _index.dividerKeys[nextId];
        _watchPageDivider = divider != null;
        // A subpixel strip of the preceding floor can remain after a reply jump.
        if ((divider != null && _atPageDivider(divider)) ||
            (nextId == _replyLandingPostId &&
                _floorInset(nextId).abs() <= 0.5)) {
          firstIdx = followingIdx;
        }
      }
      final post = posts[firstIdx];
      final previous = _readingPosition.value;
      final postChanged =
          post.id != _lastVisiblePostId || post.sortKey != _lastVisibleSortKey;
      _lastVisiblePostId = post.id;
      _lastVisibleSortKey = post.sortKey;
      _currentReadingPage.value = _resolveCurrentReadingPage();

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
      _syncMinimapViewport();
      _syncDiagnosticContext(visiblePost: post);

      if (!postChanged) return;
      _scheduleReadFlush();
    }
  }

  void _scheduleReadFlush() {
    _readFlushDebounce?.cancel();
    _readFlushDebounce = Timer(
      const Duration(milliseconds: 1200),
      () => unawaited(_flushReadProgress()),
    );
  }

  void _scrollByViewportFraction(double fraction) {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (!widget.isWide && pos.userScrollDirection != ScrollDirection.idle) {
      _minimapScrollPulse.value++;
    }
    _syncMinimapViewport();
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
    if (!_listController.isAttached || !_scrollController.hasClients) return;
    final range = _listController.visibleRange;
    final posts = _visiblePosts;
    if (range == null || posts.isEmpty) return;
    final index = (range.$1 + delta).clamp(0, posts.length - 1);
    if (index >= _listController.numberOfItems) return;
    final position = _scrollController.position;
    if (position.isScrollingNotifier.value) position.jumpTo(position.pixels);
    unawaited(HapticFeedback.selectionClick());
    final target = _postKeys[posts[index].id]?.currentContext
        ?.findRenderObject();
    final duration = DejavuMotion.standard(context);
    if (target != null && target.attached) {
      unawaited(
        position.ensureVisible(
          target,
          duration: duration,
          curve: DejavuMotion.standardCurve,
        ),
      );
    } else {
      // A single tall post can put its neighbor outside the sliver's cache.
      _listController.animateToItem(
        index: index,
        scrollController: _scrollController,
        alignment: 0,
        duration: (_) => duration,
        curve: (_) => DejavuMotion.standardCurve,
      );
    }
  }

  List<GalleryImageItem> _buildThreadGallery(
    List<Post> posts, {
    String? tagPrefix,
  }) {
    final gallery = <GalleryImageItem>[];
    final referer = ref
        .read(forumAdapterProvider)
        .threadWebUri(widget.selection.threadId);
    for (final post in posts) {
      final imgs = post.content.collectImages();
      for (var i = 0; i < imgs.length; i++) {
        gallery.add(
          GalleryImageItem(
            target: AiImageTarget(
              threadId: widget.selection.threadId,
              postId: post.id,
              floor: post.floor,
              imageIndex: i + 1,
              image: imgs[i],
              ref: '#${post.floor ?? 1}·${i + 1}',
            ),
            askFloor: () => widget.onAskFloor?.call(post),
            url: imgs[i].url,
            thumbUrl: imgs[i].thumbUrl,
            attachmentId: imgs[i].attachmentId,
            referer: referer,
            heroTag: '${tagPrefix ?? 'img_${post.id}_'}$i',
            postId: post.id,
            floor: post.floor,
            authorName: post.authorName,
          ),
        );
      }
    }
    return gallery;
  }

  void _openGalleryAt(String heroTag, List<Post> posts, {String? tagPrefix}) {
    final items = _buildThreadGallery(posts, tagPrefix: tagPrefix);
    final idx = items.indexWhere((e) => e.heroTag == heroTag);
    if (idx == -1) return;
    final deps = ref.read(appDependenciesProvider);
    unawaited(
      ImageGalleryPage.open(
        context,
        items: items,
        initialIndex: idx,
        imageBuilder: widget.galleryImageBuilder,
        store: deps.imageStore,
        saver: deps.imageSaveService,
      ),
    );
  }

  ReaderHistoryEntry _currentHistoryEntry() {
    final visibleId = _lastVisiblePostId;
    final locator = (visibleId != null && visibleId.isNotEmpty)
        ? ContainingPost(visibleId)
        : widget.selection.locator;
    return ReaderHistoryEntry(
      selection: ThreadSelection(
        readOrigin: widget.selection.readOrigin,
        readTopic: widget.selection.readTopic,
        returnToDaily: widget.selection.returnToDaily,
        threadId: widget.selection.threadId,
        locator: locator,
        initialTitle: _title.isNotEmpty
            ? _title
            : widget.selection.initialTitle,
        boardId: _boardId.isNotEmpty ? _boardId : widget.selection.boardId,
        authorName: widget.selection.authorName,
        replyCount: widget.selection.replyCount,
      ),
      title: _title.isNotEmpty
          ? _title
          : (widget.selection.initialTitle ?? '#${widget.selection.threadId}'),
      floor: _readingPosition.value.floor,
    );
  }

  void _openReferencedThread(String threadId, String postId) {
    unawaited(HapticFeedback.selectionClick());
    if (widget.isWide) {
      ref
          .read(readerHistoryStackProvider.notifier)
          .push(_currentHistoryEntry());
    }
    widget.onOpenThread?.call(
      ThreadSelection(
        threadId: threadId,
        locator: ContainingPost(postId),
        spotlightOnEnter: true,
      ),
    );
  }

  Future<void> _navigateSameThreadTarget(ThreadLinkTarget target) async {
    if (target.authorId != null && target.authorId!.isNotEmpty) {
      setState(() {
        _filterAuthorId = target.authorId;
        _filterAuthorName = null;
      });
    }
    if (target.lastPage) {
      await _loadAnchor(const LastPage(), force: true, navigate: true);
      return;
    }
    if (target.page != null && target.page! >= 1) {
      await _loadAnchor(PageNumber(target.page!), force: false, navigate: true);
      return;
    }
    // Bare link to the same thread: jump gently to top or stay in place.
    if (_scrollController.hasClients) {
      unawaited(
        _scrollController.animateTo(
          0,
          duration: DejavuMotion.standard(context),
          curve: DejavuMotion.standardCurve,
        ),
      );
    }
  }

  void _openForumOrExternalUrl(
    String rawUrl, {
    required Post sourcePost,
    String sourceLabel = '正文链接',
    ForumLinkOpenMode mode = ForumLinkOpenMode.peek,
    CachedThreadLinkMeta? cachedMeta,
  }) {
    unawaited(
      handleForumOrExternalUrl(
        context,
        ref,
        rawUrl,
        mode: mode,
        currentThreadId: widget.selection.threadId,
        onLocateSameThreadPost: (pid) => locatePost(
          pid,
          sourcePostId: sourcePost.id,
          sourceFloor: sourcePost.floor,
        ),
        onNavigateSameThread: _navigateSameThreadTarget,
        pushOrigin: widget.isWide ? _currentHistoryEntry() : null,
        onOpenThreadOverride: widget.onOpenThread,
        sourceLabel: sourceLabel,
        cachedMeta: cachedMeta,
        imageWidgetBuilder: widget.imageWidgetBuilder,
        galleryImageBuilder: widget.galleryImageBuilder,
      ),
    );
  }

  void _openResolvedForumLink(
    ForumLinkTarget target, {
    required Post sourcePost,
    required ForumLinkOpenMode mode,
    CachedThreadLinkMeta? cachedMeta,
    String sourceLabel = '正文站内引用',
  }) {
    unawaited(
      openResolvedForumLink(
        context,
        ref,
        target,
        mode: mode,
        currentThreadId: widget.selection.threadId,
        onLocateSameThreadPost: (pid) => locatePost(
          pid,
          sourcePostId: sourcePost.id,
          sourceFloor: sourcePost.floor,
        ),
        onNavigateSameThread: _navigateSameThreadTarget,
        pushOrigin: widget.isWide ? _currentHistoryEntry() : null,
        onOpenThreadOverride: widget.onOpenThread,
        sourceLabel: sourceLabel,
        cachedMeta: cachedMeta,
        imageWidgetBuilder: widget.imageWidgetBuilder,
        galleryImageBuilder: widget.galleryImageBuilder,
      ),
    );
  }

  void _navigateBackInReaderHistory() {
    final prev = ref.read(readerHistoryStackProvider.notifier).pop();
    if (prev == null) return;
    unawaited(HapticFeedback.selectionClick());
    if (widget.onOpenThread != null) {
      widget.onOpenThread!(prev.selection);
    } else {
      ref.read(selectedThreadProvider.notifier).select(prev.selection);
    }
  }

  ImageFloorActions _imageFloorActions(Post post, bool aiEnabled) {
    final savedNote = _threadNotesByPostId[post.id];
    return (
      floor: post.floor,
      askAi: aiEnabled && widget.onAskFloor != null && !post.isDeleted
          ? () => widget.onAskFloor!(post)
          : null,
      isBookmarked: savedNote != null,
      hasNote: savedNote?.hasNote ?? false,
      toggleBookmark: !post.isDeleted
          ? () => unawaited(_handlePostBookmarkTap(post))
          : null,
      editBookmarkNote: savedNote != null
          ? () => _openPostNoteEditorDirect(savedNote)
          : null,
      removeBookmark: savedNote != null
          ? () => unawaited(_removePostBookmarkWithUndo(post))
          : null,
      copyText: () => _copyFloorText(post.content.plainText()),
      copyLink: () => _copyFloorText(
        ref
            .read(forumAdapterProvider)
            .threadWebUri(widget.selection.threadId, postId: post.id)
            .toString(),
      ),
      openBrowser: () => _openPostInBrowser(post.id),
    );
  }

  void _copyFloorText(String text) {
    unawaited(Clipboard.setData(ClipboardData(text: text)));
    unawaited(HapticFeedback.lightImpact());
  }

  void _openPostInBrowser(String postId) {
    final uri = ref
        .read(forumAdapterProvider)
        .threadWebUri(widget.selection.threadId, postId: postId);
    unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
  }

  void _syncDiagnosticContext({Post? visiblePost}) {
    final hub = ref.read(appDependenciesProvider).debugHub;
    final post = visiblePost ?? _visiblePosts.firstOrNull;
    hub.updateActiveContext(
      DiagnosticViewContext(
        route: '/thread/${widget.selection.threadId}',
        threadId: widget.selection.threadId,
        page: _minLoadedPage,
        totalPages: _totalPages,
        postId: post?.id ?? _lastVisiblePostId,
        floor: post?.floor ?? _readingPosition.value.floor,
        boardId: _boardId.isNotEmpty ? _boardId : widget.selection.boardId,
      ),
    );
  }

  DiagnosticViewContext _floorDiagnosticContext(Post post) =>
      DiagnosticViewContext(
        route: '/thread/${widget.selection.threadId}',
        threadId: widget.selection.threadId,
        page: _minLoadedPage,
        totalPages: _totalPages,
        postId: post.id,
        floor: post.floor,
        boardId: _boardId.isNotEmpty ? _boardId : widget.selection.boardId,
      );

  void _recordFloorFault(Post post, Object error, StackTrace stack) {
    final hub = ref.read(appDependenciesProvider).debugHub;
    hub.recordError(
      error,
      stack,
      source: 'floor_render',
      route: '/thread/${widget.selection.threadId}',
      threadId: widget.selection.threadId,
      page: _minLoadedPage,
      postId: post.id,
      floor: post.floor,
    );
  }

  void _copyFloorFaultDiagnostic(Post post) {
    final hub = ref.read(appDependenciesProvider).debugHub;
    final text = hub.buildCompactFeedbackText(
      symptom: '排版/链接异常',
      viewContext: _floorDiagnosticContext(post),
      irSummaryLine: ContentIrSkeleton.compactSummary(post),
    );
    unawaited(Clipboard.setData(ClipboardData(text: text)));
    unawaited(HapticFeedback.lightImpact());
  }

  void _openFloorFeedback(
    Post post, {
    Rect? anchorRect,
    String? initialSymptom,
  }) {
    unawaited(
      showEditorialQuickFeedback(
        context,
        anchorRect: anchorRect,
        launch: FeedbackLaunchContext(
          initialSymptom: initialSymptom,
          viewContext: _floorDiagnosticContext(post),
          focusPost: post,
          loadedPosts: _allPosts,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final profile = DejavuLayoutProfile.of(context);
    final settings = ref.watch(appSettingsProvider);
    final aiPaneOpen = widget.isWide && ref.watch(aiSidePaneOpenProvider);
    final autoHideChrome = !widget.isWide || profile.isPhoneLandscape;
    return ValueListenableBuilder(
      valueListenable: _chrome,
      child: ReadingScope(
        threadId: widget.selection.threadId,
        child: _buildCanvas(
          tokens,
          type,
          aiEnabled: settings.aiEnabled,
          dimImagesInDarkMode: settings.dimImagesInDarkMode,
          mergeConsecutiveImages: settings.mergeConsecutiveImages,
          autoFullImageMode: settings.autoFullImageMode,
          isLlmConfigured: settings.isLlmConfigured,
          minimapEnabled: settings.readerMinimapEnabled,
        ),
      ),
      builder: (context, chrome, canvas) => _buildReaderFrame(
        context,
        tokens,
        type,
        canvas!,
        showTitle: chrome.showTitle,
        hideChrome: autoHideChrome && chrome.hidden,
        aiEnabled: settings.aiEnabled,
        aiPaneOpen: aiPaneOpen,
        minimapEnabled: settings.readerMinimapEnabled,
        minimapDesktopMode: settings.readerMinimapDesktopMode,
        minimapDwellPrefetch: settings.readerMinimapDwellPrefetch,
      ),
    );
  }

  Widget _buildCanvas(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required bool aiEnabled,
    required bool isLlmConfigured,
    required bool dimImagesInDarkMode,
    required bool mergeConsecutiveImages,
    required AutoFullImageMode autoFullImageMode,
    required bool minimapEnabled,
  }) {
    final allPosts = _allPosts;
    final posts = _visiblePosts;
    final entryPostId = _entrySnapshot?.lastReadPostId;
    final newReplies = _newReplies(posts);
    final opAuthorId = _opAuthorId;
    final indexById = _index.postsById;
    final pageStarts = _index.pageStarts;
    final threadId = widget.selection.threadId;
    final inlineNoteDisplayMode = ref.watch(
      appSettingsProvider.select((s) => s.readerInlineNoteDisplayMode),
    );
    final aiState = ref.watch(aiTaskOrchestratorProvider);
    final runningThreadAiTask = aiState.runningTaskForThread(threadId);
    final unreadThreadAiTask = aiState.unreadCompletedTaskForThread(threadId);
    final cachedReplyTargets = _index.cachedReplyTargets(
      ref.watch(forumRepositoryProvider),
    );
    final catalog = ref.watch(boardCatalogProvider);
    final adapterForLinks = ref.watch(forumAdapterProvider);
    final debugHub = ref.watch(appDependenciesProvider).debugHub;
    ForumLinkTarget? resolveLinkRaw(String rawUrl) =>
        adapterForLinks is ForumLinkResolver
        ? (adapterForLinks as ForumLinkResolver).resolveForumLink(rawUrl)
        : null;
    ForumLinkTarget? resolveLinkSafe(String rawUrl) {
      if (adapterForLinks is! ForumLinkResolver) return null;
      try {
        return (adapterForLinks as ForumLinkResolver).resolveForumLink(rawUrl);
      } catch (error, stack) {
        debugHub.recordError(
          error,
          stack,
          source: 'forum_link_resolve',
          route: '/thread/$threadId',
          threadId: threadId,
          page: _minLoadedPage,
        );
        return null;
      }
    }

    final cachedLinkMetas = _index.cachedLinkMetas(
      ref.watch(forumRepositoryProvider),
      resolveLinkRaw,
      onResolveError: (error, stack, post) =>
          _recordFloorFault(post, error, stack),
    );
    final resolveLink = resolveLinkSafe;
    final loadingPrevious = _loadingPages.contains(_minLoadedPage - 1);

    final avatarCache = ref.watch(avatarCacheProvider);
    final adapter = ref.watch(forumAdapterProvider);
    final deps = ref.watch(appDependenciesProvider);
    final service = deps.attachmentService;
    final ReaderAttachmentEnvironment? attachmentEnvironment = service == null
        ? null
        : (
            service: service,
            referer: adapter.threadWebUri(threadId),
            openThread: () => unawaited(
              launchUrl(
                adapter.threadWebUri(threadId),
                mode: LaunchMode.externalApplication,
              ),
            ),
          );
    final ReaderImageEnvironment imageEnvironment = (
      store: deps.imageStore,
      saver: deps.imageSaveService,
      network: deps.networkPolicy,
      mode: autoFullImageMode,
      referer: adapter.threadWebUri(threadId),
    );
    final videoEnvironment = ReaderVideoEnvironment(
      resolver: deps.videoMediaResolver,
      coordinator: _videoCoordinator,
      imageStore: deps.imageStore,
      onOpenExternalUrl: (url) => unawaited(
        launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
      ),
      sessionFactory:
          widget.videoSessionFactory ??
          (uri, headers) => VideoPlayerEditorialSession(uri, headers),
    );
    if (_initialLoading && allPosts.isEmpty) {
      return _buildSkeletonCanvas(tokens, type);
    }
    if (_errorMessage != null && allPosts.isEmpty) {
      return EditorialEmptyState(
        icon: FLucideIcons.wifiOff,
        title: _isOffline ? '离线，无法读取该页' : '加载失败',
        subtitle: _errorMessage,
        actionLabel: '重试',
        onAction: () => unawaited(_loadSelection(force: true)),
      );
    }
    if (_filterSavedOnly && _threadNotes.isEmpty) {
      return EditorialEmptyState(
        icon: FLucideIcons.bookmark,
        title: '本帖暂无收藏楼层',
        subtitle: '在任意楼层轻点书签即可永久留存快照与批注',
        actionLabel: '恢复全部楼层',
        onAction: _clearViewFilter,
      );
    }
    if (_filterVideoOnly && posts.isEmpty) {
      return EditorialEmptyState(
        icon: FLucideIcons.play,
        title: '当前已加载页暂无视频楼层',
        subtitle: '可切回全部楼层，或翻至其他页查看视频分享。',
        actionLabel: '恢复全部楼层',
        onAction: _clearViewFilter,
      );
    }
    if (_filterAuthorId != null && posts.isEmpty) {
      return EditorialEmptyState(
        icon: FLucideIcons.user,
        title: _filterAuthorName != null
            ? '当前已加载页暂无 $_filterAuthorName 发言'
            : '当前已加载页暂无楼主发言',
        subtitle: '可切回全部楼层，或前往其他页查看。',
        actionLabel: '查看全部楼层',
        onAction: _clearViewFilter,
      );
    }
    final savedItems = _filterSavedOnly
        ? _savedViewInterleavedItems
        : const <({Post? post, LocalPostNote? uncachedNote})>[];
    final uncachedSavedCount = _filterSavedOnly
        ? savedItems.where((e) => e.uncachedNote != null).length
        : 0;

    final scrollView = CustomScrollView(
      controller: _scrollController,
      scrollBehavior: minimapEnabled
          ? ScrollConfiguration.of(context).copyWith(scrollbars: false)
          : null,
      scrollCacheExtent: const ScrollCacheExtent.viewport(1.5),
      slivers: <Widget>[
        if (_hasActiveViewFilter)
          SliverToBoxAdapter(
            child: _ReaderViewFilterBanner(
              label: _filterSavedOnly
                  ? (uncachedSavedCount > 0
                        ? '仅看 ${savedItems.length} 条收藏楼层（含 $uncachedSavedCount 条未加载页快照）'
                        : '仅看 ${savedItems.length} 条收藏楼层')
                  : _filterVideoOnly
                  ? '仅看视频楼层（${posts.length} 楼）'
                  : (_viewFilterMode == _ReaderViewFilterMode.op
                        ? '仅看楼主发言（${posts.length} 楼）'
                        : '仅看 ${_filterAuthorName ?? 'TA'} 发言（${posts.length} 楼）'),
              onExpandAll: _clearViewFilter,
            ),
          ),
        if (!_filterSavedOnly && _minLoadedPage > 1)
          SliverToBoxAdapter(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: EditorialButton(
                  label: loadingPrevious
                      ? '正在加载上一页…'
                      : '加载上一页（第 ${_minLoadedPage - 1} 页）',
                  compact: true,
                  variant: EditorialButtonVariant.subtle,
                  onPressed: loadingPrevious ? null : _loadPreviousPage,
                ),
              ),
            ),
          ),
        _SliverStickyFloorOverlay(
          readingMetrics: (type.bodyFontSize, type.blockSpacing),
          pinnedDividerColor: tokens.borderSubtle,
          header: _PinnedFloorHeaderHost(
            version: (
              _filterSavedOnly ? savedItems.length : posts.length,
              _minLoadedPage,
              _maxLoadedPage,
              _filterAuthorId,
              _filterSavedOnly,
              _filterVideoOnly,
              _spotlightPostId,
              _spotlightIsAi,
              aiEnabled,
              _notesRevision,
            ),
            builder: (context, activeIndex) {
              if (activeIndex == null || activeIndex < 0) {
                return const SizedBox.shrink();
              }
              final Post? resolvedPost;
              if (_filterSavedOnly) {
                if (activeIndex >= savedItems.length) {
                  return const SizedBox.shrink();
                }
                resolvedPost = savedItems[activeIndex].post;
              } else {
                if (activeIndex >= posts.length) {
                  return const SizedBox.shrink();
                }
                resolvedPost = posts[activeIndex];
              }
              if (resolvedPost == null) {
                return const SizedBox.shrink();
              }
              final tokens = DejavuThemeTokens.of(context);
              final post = resolvedPost;
              final isOpHero =
                  activeIndex == 0 &&
                  (post.floor == 1 ||
                      (post.floor == null &&
                          _minLoadedPage == 1 &&
                          post.id == allPosts.first.id));
              final isDesktop = DejavuMotion.isDesktopPlatform();
              final avatarUri = adapter.avatarUri(post.authorId);
              final avatarProvider = avatarUri == null
                  ? null
                  : AvatarImageProvider(
                      cache: avatarCache,
                      userId: post.authorId,
                      uri: avatarUri,
                    );
              final spotlighted = _spotlightPostId == post.id;
              final spotlightBg = spotlighted
                  ? (_spotlightIsAi
                        ? tokens.accentAiSoft
                        : tokens.accentPrimarySoft)
                  : Colors.transparent;
              final headerBg = spotlighted
                  ? Color.alphaBlend(spotlightBg, tokens.bgCanvas)
                  : tokens.bgCanvas;
              final askFloor =
                  (aiEnabled && widget.onAskFloor != null && !post.isDeleted)
                  ? () => widget.onAskFloor!(post)
                  : null;
              final savedNote = _threadNotesByPostId[post.id];
              final toggleBookmark = !post.isDeleted
                  ? (Rect? anchorRect) => unawaited(
                      _handlePostBookmarkTap(post, anchorRect: anchorRect),
                    )
                  : null;
              final editBookmarkNote = savedNote != null
                  ? () => _openPostNoteEditorDirect(savedNote)
                  : null;
              final removeBookmark = savedNote != null
                  ? () => unawaited(_removePostBookmarkWithUndo(post))
                  : null;
              void openPostInBrowser() {
                final uri = ref
                    .read(forumAdapterProvider)
                    .threadWebUri(widget.selection.threadId, postId: post.id);
                unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
              }

              void copyPlainText() {
                unawaited(
                  Clipboard.setData(
                    ClipboardData(text: post.content.plainText()),
                  ),
                );
                unawaited(HapticFeedback.lightImpact());
              }

              void copyPostLink() {
                final uri = ref
                    .read(forumAdapterProvider)
                    .threadWebUri(widget.selection.threadId, postId: post.id);
                unawaited(
                  Clipboard.setData(ClipboardData(text: uri.toString())),
                );
                unawaited(HapticFeedback.lightImpact());
              }

              return SelectionContainer.disabled(
                child: RepaintBoundary(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: DejavuThemeTokens.maxReadingWidth,
                      ),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onSecondaryTapDown: isDesktop
                            ? (details) => unawaited(
                                _showFloorContextMenu(
                                  context,
                                  details.globalPosition,
                                  onReplyFloor:
                                      _supportsPosting && !post.isDeleted
                                      ? () => _openReplyComposer(
                                          targetPost: post,
                                          mode: ReplyTargetMode.reply,
                                        )
                                      : null,
                                  onQuoteFloor:
                                      _supportsPosting && !post.isDeleted
                                      ? () => _openReplyComposer(
                                          targetPost: post,
                                          mode: ReplyTargetMode.quote,
                                        )
                                      : null,
                                  onEditFloor: _canEditPost(post)
                                      ? () =>
                                            unawaited(_openEditPostModal(post))
                                      : null,
                                  isFirstPost: post.floor == 1,
                                  onAskFloor: askFloor,
                                  onFindSimilar: _findSimilarTo(post),
                                  isBookmarked:
                                      savedNote?.explicitBookmark ?? false,
                                  hasNote: savedNote?.hasNote ?? false,
                                  onAddBookmark: toggleBookmark != null
                                      ? () => toggleBookmark(null)
                                      : null,
                                  onEditNote: editBookmarkNote,
                                  onRemoveBookmark: removeBookmark,
                                  onCopyPlainText: copyPlainText,
                                  onCopyPostLink: copyPostLink,
                                  onOpenPostInBrowser: openPostInBrowser,
                                  onReportFloorIssue: () => _openFloorFeedback(
                                    post,
                                    anchorRect: Rect.fromLTWH(
                                      details.globalPosition.dx,
                                      details.globalPosition.dy,
                                      1,
                                      1,
                                    ),
                                  ),
                                ),
                              )
                            : null,
                        onLongPress: !isDesktop
                            ? () => unawaited(
                                _showMobileFloorActionSheet(
                                  context,
                                  post: post,
                                  onReplyFloor:
                                      _supportsPosting && !post.isDeleted
                                      ? () => _openReplyComposer(
                                          targetPost: post,
                                          mode: ReplyTargetMode.reply,
                                        )
                                      : null,
                                  onQuoteFloor:
                                      _supportsPosting && !post.isDeleted
                                      ? () => _openReplyComposer(
                                          targetPost: post,
                                          mode: ReplyTargetMode.quote,
                                        )
                                      : null,
                                  onEditFloor: _canEditPost(post)
                                      ? () =>
                                            unawaited(_openEditPostModal(post))
                                      : null,
                                  onAskFloor: askFloor,
                                  onFindSimilar: _findSimilarTo(post),
                                  isBookmarked:
                                      savedNote?.explicitBookmark ?? false,
                                  hasNote: savedNote?.hasNote ?? false,
                                  onAddBookmark: toggleBookmark != null
                                      ? () => toggleBookmark(null)
                                      : null,
                                  onEditNote: editBookmarkNote,
                                  onRemoveBookmark: removeBookmark,
                                  onCopyPlainText: copyPlainText,
                                  onCopyPostLink: copyPostLink,
                                  onOpenPostInBrowser: openPostInBrowser,
                                  onReportFloorIssue: () =>
                                      _openFloorFeedback(post),
                                ),
                              )
                            : null,
                        child: _FloorBylineHeader(
                          key: ValueKey<String>(
                            'pinned_floor_header_${post.id}',
                          ),
                          post: post,
                          isOpHero: isOpHero,
                          isOpAuthor:
                              opAuthorId != null && post.authorId == opAuthorId,
                          backgroundColor: headerBg,
                          avatarProvider: avatarProvider,
                          onTapAuthor: () => _openAuthorDossier(post),
                          onTapClientTagUrl: post.clientTagUrl == null
                              ? null
                              : () => _openForumOrExternalUrl(
                                  post.clientTagUrl!,
                                  sourcePost: post,
                                  sourceLabel: '客户端标签',
                                ),
                          onReplyFloor: _supportsPosting && !post.isDeleted
                              ? () => _openReplyComposer(
                                  targetPost: post,
                                  mode: ReplyTargetMode.reply,
                                )
                              : null,
                          isBookmarked: savedNote?.explicitBookmark ?? false,
                          hasNote: savedNote?.hasNote ?? false,
                          onToggleBookmark: toggleBookmark,
                          isPinnedOverlay: true,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          sliver: _filterSavedOnly
              ? SuperSliverList.builder(
                  listController: _listController,
                  itemCount: savedItems.length,
                  itemBuilder: (context, index) {
                    final item = savedItems[index];
                    final uncached = item.uncachedNote;
                    if (uncached != null) {
                      return _UncachedSavedSnapshotCard(
                        key: ValueKey<String>(
                          'uncached_saved_snapshot_${uncached.postId}',
                        ),
                        note: uncached,
                        dimImagesInDarkMode: dimImagesInDarkMode,
                        mergeConsecutiveImages: mergeConsecutiveImages,
                        imageEnvironment: imageEnvironment,
                        onEditNote: () => _openPostNoteEditorDirect(uncached),
                        onLoadPage: () =>
                            unawaited(_loadUncachedNoteLivePage(uncached)),
                        onLocatePost: (pid) => unawaited(
                          locatePost(
                            pid,
                            sourcePostId: uncached.postId,
                            sourceFloor: uncached.floor,
                          ),
                        ),
                        onOpenImage: (tag, _) => _openGalleryAt(
                          tag,
                          <Post>[
                            Post(
                              id: uncached.postId,
                              sortKey: uncached.floor ?? 0,
                              floor: uncached.floor,
                              authorName: uncached.authorName,
                              authorId: uncached.authorId,
                              postedAt: uncached.postedAt,
                              content: uncached.content,
                              rawHtml: '',
                              contentHash: '',
                            ),
                          ],
                          tagPrefix:
                              'reader_saved_snapshot_${uncached.postId}_',
                        ),
                      );
                    }
                    final post = item.post!;
                    final savedNote = _threadNotesByPostId[post.id];
                    final isOpHero =
                        post.floor == 1 ||
                        (opAuthorId != null && post.authorId == opAuthorId);
                    final floorActions = _imageFloorActions(post, aiEnabled);
                    return _FloorCard(
                      postIndex: index,
                      savedNote: savedNote,
                      onToggleBookmark: !post.isDeleted
                          ? (anchorRect) => unawaited(
                              _handlePostBookmarkTap(
                                post,
                                anchorRect: anchorRect,
                              ),
                            )
                          : null,
                      onEditNote: savedNote != null
                          ? () => _openPostNoteEditorDirect(savedNote)
                          : null,
                      onRemoveBookmark: savedNote != null
                          ? () => unawaited(_removePostBookmarkWithUndo(post))
                          : null,
                      hasNewRepliesDivider: false,
                      masthead: null,
                      showBottomBorder: index < savedItems.length - 1,
                      post: post,
                      threadTitle: _title,
                      boardLabel: ref
                          .read(boardCatalogProvider)
                          .label(_boardId),
                      typeLabel: _typeLabel,
                      replyCount:
                          widget.selection.replyCount ??
                          (allPosts.length - 1).clamp(0, 999999),
                      isOpHero: isOpHero,
                      isOpAuthor:
                          opAuthorId != null && post.authorId == opAuthorId,
                      spotlighted: _spotlightPostId == post.id,
                      spotlightIsAi: _spotlightIsAi,
                      avatarCache: avatarCache,
                      avatarUri: adapter.avatarUri(post.authorId),
                      dimmedByColorFocus:
                          (_minimapColorFocus != null &&
                              !(_highlightsByPostId[post.id]?.any(
                                    (h) => h.color == _minimapColorFocus,
                                  ) ??
                                  false)) ||
                          (_minimapVideoFocus &&
                              !_postHasRecognizedVideos(post)),
                      contentView: SafeFloorBodyBoundary(
                        post: post,
                        onError: (err, st) => _recordFloorFault(post, err, st),
                        onCopyDiagnostic: () => _copyFloorFaultDiagnostic(post),
                        onOpenFeedback: (rect) => _openFloorFeedback(
                          post,
                          anchorRect: rect,
                          initialSymptom: '页面白屏/崩溃',
                        ),
                        onOpenInBrowser: () => _openPostInBrowser(post.id),
                        buildBody: (_) => PostContentView(
                          content: post.content,
                          postId: post.id,
                          threadId: threadId,
                          dimImagesInDarkMode: dimImagesInDarkMode,
                          mergeConsecutiveImages: mergeConsecutiveImages,
                          imageEnvironment: imageEnvironment,
                          attachmentEnvironment: attachmentEnvironment,
                          videoEnvironment: videoEnvironment,
                          imageFloor: floorActions,
                          replyImageFloor: (target) =>
                              _imageFloorActions(target, aiEnabled),
                          replyTargets: (
                            loaded: indexById,
                            cached: cachedReplyTargets,
                            previousVisiblePostId: index == 0
                                ? null
                                : (index > 0
                                      ? savedItems[index - 1].post?.id
                                      : null),
                          ),
                          highlights: withPreview(
                            post.id,
                            _highlightsByPostId[post.id] ?? const [],
                          ),
                          explanation: streamFor(post.id),
                          onExplainAi: (hl, mode) =>
                              _explain(post, existing: hl, mode: mode),
                          onEscalateToStudio: (hl) =>
                              _escalateToStudio(hl, post),
                          searchHighlightQuery: _findQuery.trim().isEmpty
                              ? null
                              : _findQuery,
                          isActiveSearchMatchFloor:
                              _activeFindHitPostId == post.id,
                          inlineNoteDisplayMode: inlineNoteDisplayMode,
                          expandedHighlightId: _expandedHighlightId,
                          editingHighlightId: _editingHighlightId,
                          quickActionHighlightId: _quickActionHighlightId,
                          selectionTracker: _selectionTracker,
                          onTapHighlight: _handleTapHighlight,
                          onChangeHighlightColor: (hl, color) =>
                              unawaited(_changeHighlightColor(hl, color)),
                          onSaveHighlightNote: _saveHighlightNote,
                          onCopyHighlight: copyHighlight,
                          onDeleteHighlight: (hl) =>
                              unawaited(_deleteHighlightWithUndo(hl)),
                          onOpenHighlightAnnotate: (hl) => setState(() {
                            _expandedHighlightId = hl.id;
                            _editingHighlightId = hl.id;
                            _quickActionHighlightId = null;
                          }),
                          onCollapseHighlightOverlay: () => setState(() {
                            cancelExplanation();
                            _expandedHighlightId = null;
                            _editingHighlightId = null;
                            _quickActionHighlightId = null;
                          }),
                          onLocatePost: (pid) => unawaited(
                            locatePost(
                              pid,
                              sourcePostId: post.id,
                              sourceFloor: post.floor,
                            ),
                          ),
                          onOpenThreadPost: widget.onOpenThread == null
                              ? null
                              : _openReferencedThread,
                          onOpenUrl: (url) => _openForumOrExternalUrl(
                            url,
                            sourcePost: post,
                            sourceLabel: '正文链接',
                          ),
                          forumLinkEnvironment: (
                            resolveLink: resolveLink,
                            cachedThreadMetas: cachedLinkMetas,
                            boardLabel: catalog.label,
                            onPeekLink: (target, meta) =>
                                _openResolvedForumLink(
                                  target,
                                  sourcePost: post,
                                  mode: ForumLinkOpenMode.peek,
                                  cachedMeta: meta,
                                ),
                            onOpenLinkDirect: (target, meta) =>
                                _openResolvedForumLink(
                                  target,
                                  sourcePost: post,
                                  mode: ForumLinkOpenMode.direct,
                                  cachedMeta: meta,
                                ),
                          ),
                          onOpenImage: (tag, _) =>
                              _openGalleryAt(tag, allPosts),
                          onOpenReplyImage: (tag, target, prefix) =>
                              _openGalleryAt(tag, [target], tagPrefix: prefix),
                          onOpenPostInBrowser: () =>
                              _openPostInBrowser(post.id),
                          onOpenReplyInBrowser: _openPostInBrowser,
                          imageWidgetBuilder: widget.imageWidgetBuilder,
                        ),
                      ),
                      onOpenPostInBrowser: floorActions.openBrowser,
                      onCopyPlainText: floorActions.copyText,
                      onCopyPostLink: floorActions.copyLink,
                      onReportFloorIssue: (anchorRect) =>
                          _openFloorFeedback(post, anchorRect: anchorRect),
                      onAskFloor:
                          (aiEnabled &&
                              widget.onAskFloor != null &&
                              !post.isDeleted)
                          ? () => widget.onAskFloor!(post)
                          : null,
                      onFindSimilar: _findSimilarTo(post),
                      onTapClientTagUrl: post.clientTagUrl == null
                          ? null
                          : () => _openForumOrExternalUrl(
                              post.clientTagUrl!,
                              sourcePost: post,
                              sourceLabel: '客户端标签',
                            ),
                      onTapAuthor: () => _openAuthorDossier(post),
                    );
                  },
                )
              : SuperSliverList.builder(
                  listController: _listController,
                  itemCount: posts.length,
                  itemBuilder: (context, index) {
                    final post = posts[index];
                    final key = _postKeys.putIfAbsent(post.id, GlobalKey.new);
                    final isOpHero =
                        index == 0 &&
                        (post.floor == 1 ||
                            (post.floor == null &&
                                _minLoadedPage == 1 &&
                                post.id == allPosts.first.id));
                    final leadingPageStart = index == 0
                        ? pageStarts[post.id]
                        : null;
                    final nextPost = index + 1 < posts.length
                        ? posts[index + 1]
                        : null;
                    final nextPageStart = pageStarts[nextPost?.id];
                    final marked = post.id == entryPostId;
                    final newReplyStart = post.id == newReplies?.firstPostId;
                    final nextHasMarker =
                        nextPost != null &&
                        (nextPost.id == entryPostId ||
                            nextPost.id == newReplies?.firstPostId);
                    final markerPage =
                        pageStarts[post.id] ??
                        (post.id == allPosts.first.id && _minLoadedPage > 1
                            ? _minLoadedPage
                            : null);
                    final showInlineBrief =
                        isOpHero &&
                        aiEnabled &&
                        widget.onOpenAiSummary != null &&
                        (runningThreadAiTask != null ||
                            _cachedSummary != null ||
                            (!_dismissedInlineNudge &&
                                isLlmConfigured &&
                                ((widget.selection.replyCount ??
                                            allPosts.length) >=
                                        12 ||
                                    _totalPages >= 2)));
                    final trailingWidgets = <Widget>[
                      if (showInlineBrief)
                        _InlineAiBriefCard(
                          cachedSummary: _cachedSummary,
                          runningTask: runningThreadAiTask,
                          unreadCompletedTask: unreadThreadAiTask,
                          replyCount:
                              widget.selection.replyCount ?? allPosts.length,
                          onOpenSummary: widget.onOpenAiSummary!,
                          onOpenQa:
                              widget.onOpenAiQa ?? widget.onOpenAiSummary!,
                          onStopRunningTask: runningThreadAiTask != null
                              ? () => ref
                                    .read(aiTaskOrchestratorProvider.notifier)
                                    .cancel(runningThreadAiTask.id)
                              : null,
                          onDismissNudge: () =>
                              setState(() => _dismissedInlineNudge = true),
                        ),
                      if (nextPageStart != null && !nextHasMarker)
                        _BookFolioDivider(
                          key: _index.dividerKeys.putIfAbsent(
                            nextPost!.id,
                            GlobalKey.new,
                          ),
                          pageNumber: nextPageStart,
                          startingFloor: nextPost.floor,
                        ),
                    ];
                    final floorActions = _imageFloorActions(post, aiEnabled);
                    final savedNote = _threadNotesByPostId[post.id];
                    final card = _FloorCard(
                      postIndex: index,
                      savedNote: savedNote,
                      onToggleBookmark: !post.isDeleted
                          ? (anchorRect) => unawaited(
                              _handlePostBookmarkTap(
                                post,
                                anchorRect: anchorRect,
                              ),
                            )
                          : null,
                      onEditNote: savedNote != null
                          ? () => _openPostNoteEditorDirect(savedNote)
                          : null,
                      onRemoveBookmark: savedNote != null
                          ? () => unawaited(_removePostBookmarkWithUndo(post))
                          : null,
                      hasNewRepliesDivider: newReplyStart,
                      masthead: marked || newReplyStart
                          ? Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (marked)
                                  _LastReadMarker(
                                    key: ValueKey('last_read_${post.id}'),
                                    page: newReplyStart ? null : markerPage,
                                  ),
                                if (newReplyStart)
                                  _NewRepliesDivider(
                                    key: ValueKey('new_replies_${post.id}'),
                                    countLabel: newReplies!.countLabel,
                                    page: markerPage,
                                  ),
                              ],
                            )
                          : null,
                      showBottomBorder: !nextHasMarker,
                      post: post,
                      threadTitle: _title,
                      boardLabel: ref
                          .read(boardCatalogProvider)
                          .label(_boardId),
                      typeLabel: _typeLabel,
                      replyCount:
                          widget.selection.replyCount ??
                          (allPosts.length - 1).clamp(0, 999999),
                      isOpHero: isOpHero,
                      isOpAuthor:
                          opAuthorId != null && post.authorId == opAuthorId,
                      spotlighted: _spotlightPostId == post.id,
                      spotlightIsAi: _spotlightIsAi,
                      avatarCache: avatarCache,
                      avatarUri: adapter.avatarUri(post.authorId),
                      dimmedByColorFocus:
                          (_minimapColorFocus != null &&
                              !(_highlightsByPostId[post.id]?.any(
                                    (h) => h.color == _minimapColorFocus,
                                  ) ??
                                  false)) ||
                          (_minimapVideoFocus &&
                              !_postHasRecognizedVideos(post)),
                      contentView: SafeFloorBodyBoundary(
                        post: post,
                        onError: (err, st) => _recordFloorFault(post, err, st),
                        onCopyDiagnostic: () => _copyFloorFaultDiagnostic(post),
                        onOpenFeedback: (rect) => _openFloorFeedback(
                          post,
                          anchorRect: rect,
                          initialSymptom: '页面白屏/崩溃',
                        ),
                        onOpenInBrowser: () => _openPostInBrowser(post.id),
                        buildBody: (_) => PostContentView(
                          content: post.content,
                          postId: post.id,
                          threadId: threadId,
                          dimImagesInDarkMode: dimImagesInDarkMode,
                          mergeConsecutiveImages: mergeConsecutiveImages,
                          imageEnvironment: imageEnvironment,
                          attachmentEnvironment: attachmentEnvironment,
                          videoEnvironment: videoEnvironment,
                          imageFloor: floorActions,
                          replyImageFloor: (target) =>
                              _imageFloorActions(target, aiEnabled),
                          replyTargets: (
                            loaded: indexById,
                            cached: cachedReplyTargets,
                            previousVisiblePostId: index == 0
                                ? null
                                : posts[index - 1].id,
                          ),
                          highlights: withPreview(
                            post.id,
                            _highlightsByPostId[post.id] ?? const [],
                          ),
                          explanation: streamFor(post.id),
                          onExplainAi: (hl, mode) =>
                              _explain(post, existing: hl, mode: mode),
                          onEscalateToStudio: (hl) =>
                              _escalateToStudio(hl, post),
                          searchHighlightQuery: _findQuery.trim().isEmpty
                              ? null
                              : _findQuery,
                          isActiveSearchMatchFloor:
                              _activeFindHitPostId == post.id,
                          inlineNoteDisplayMode: inlineNoteDisplayMode,
                          expandedHighlightId: _expandedHighlightId,
                          editingHighlightId: _editingHighlightId,
                          quickActionHighlightId: _quickActionHighlightId,
                          selectionTracker: _selectionTracker,
                          onTapHighlight: _handleTapHighlight,
                          onChangeHighlightColor: (hl, color) =>
                              unawaited(_changeHighlightColor(hl, color)),
                          onSaveHighlightNote: _saveHighlightNote,
                          onCopyHighlight: copyHighlight,
                          onDeleteHighlight: (hl) =>
                              unawaited(_deleteHighlightWithUndo(hl)),
                          onOpenHighlightAnnotate: (hl) => setState(() {
                            _expandedHighlightId = hl.id;
                            _editingHighlightId = hl.id;
                            _quickActionHighlightId = null;
                          }),
                          onCollapseHighlightOverlay: () => setState(() {
                            cancelExplanation();
                            _expandedHighlightId = null;
                            _editingHighlightId = null;
                            _quickActionHighlightId = null;
                          }),
                          onLocatePost: (pid) => unawaited(
                            locatePost(
                              pid,
                              sourcePostId: post.id,
                              sourceFloor: post.floor,
                            ),
                          ),
                          onOpenThreadPost: widget.onOpenThread == null
                              ? null
                              : _openReferencedThread,
                          onOpenUrl: (url) => _openForumOrExternalUrl(
                            url,
                            sourcePost: post,
                            sourceLabel: '正文链接',
                          ),
                          forumLinkEnvironment: (
                            resolveLink: resolveLink,
                            cachedThreadMetas: cachedLinkMetas,
                            boardLabel: catalog.label,
                            onPeekLink: (target, meta) =>
                                _openResolvedForumLink(
                                  target,
                                  sourcePost: post,
                                  mode: ForumLinkOpenMode.peek,
                                  cachedMeta: meta,
                                ),
                            onOpenLinkDirect: (target, meta) =>
                                _openResolvedForumLink(
                                  target,
                                  sourcePost: post,
                                  mode: ForumLinkOpenMode.direct,
                                  cachedMeta: meta,
                                ),
                          ),
                          onOpenImage: (tag, _) =>
                              _openGalleryAt(tag, allPosts),
                          onOpenReplyImage: (tag, target, prefix) =>
                              _openGalleryAt(tag, [target], tagPrefix: prefix),
                          onOpenPostInBrowser: () =>
                              _openPostInBrowser(post.id),
                          onOpenReplyInBrowser: _openPostInBrowser,
                          imageWidgetBuilder: widget.imageWidgetBuilder,
                        ),
                      ),
                      onOpenPostInBrowser: floorActions.openBrowser,
                      onCopyPlainText: floorActions.copyText,
                      onCopyPostLink: floorActions.copyLink,
                      onReportFloorIssue: (anchorRect) =>
                          _openFloorFeedback(post, anchorRect: anchorRect),
                      onReplyFloor: _supportsPosting && !post.isDeleted
                          ? () => _openReplyComposer(
                              targetPost: post,
                              mode: ReplyTargetMode.reply,
                            )
                          : null,
                      onQuoteFloor: _supportsPosting && !post.isDeleted
                          ? () => _openReplyComposer(
                              targetPost: post,
                              mode: ReplyTargetMode.quote,
                            )
                          : null,
                      onEditFloor: _canEditPost(post)
                          ? () => unawaited(_openEditPostModal(post))
                          : null,
                      onTapClientTagUrl: post.clientTagUrl == null
                          ? null
                          : () => _openForumOrExternalUrl(
                              post.clientTagUrl!,
                              sourcePost: post,
                              sourceLabel: '客户端标签',
                            ),
                      onAskFloor: floorActions.askAi,
                      onFindSimilar: _findSimilarTo(post),
                      onTapAuthor: () => _openAuthorDossier(post),
                      trailing: trailingWidgets.isEmpty
                          ? null
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: trailingWidgets,
                            ),
                    );

                    final keyedCard = KeyedSubtree(key: key, child: card);

                    if (leadingPageStart != null && !marked && !newReplyStart) {
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          _BookFolioDivider(
                            pageNumber: leadingPageStart,
                            startingFloor: post.floor,
                          ),
                          keyedCard,
                        ],
                      );
                    }
                    return keyedCard;
                  },
                ),
        ),
        SliverToBoxAdapter(child: _buildFooter(tokens, type)),
        if (_replyLandingOffset case final offset?)
          SliverLayoutBuilder(
            builder: (_, constraints) => SliverToBoxAdapter(
              child: SizedBox(
                height: math.max(
                  0,
                  offset +
                      constraints.viewportMainAxisExtent -
                      constraints.precedingScrollExtent,
                ),
              ),
            ),
          ),
      ],
    );

    return SelectionArea(
      onSelectionChanged: (content) {
        final next = content?.plainText.trim() ?? '';
        _lastSelectedText = next;
        if (next.isEmpty) {
          _selectionTracker.clearAll();
        }
      },
      contextMenuBuilder: (ctx, selectableRegionState) {
        final exactHit = _resolveExactHighlightSelection();
        final selected =
            exactHit?.selection.exactText ?? _lastSelectedText.trim();
        final targetPost =
            exactHit?.post ??
            (selected.isEmpty ? null : _resolveSelectedHighlightPost(selected));
        if (selected.isNotEmpty && targetPost != null) {
          final anchors = selectableRegionState.contextMenuAnchors;
          return TextSelectionToolbar(
            anchorAbove: anchors.primaryAnchor,
            anchorBelow: anchors.secondaryAnchor ?? anchors.primaryAnchor,
            toolbarBuilder: (toolbarCtx, child) => child,
            children: <Widget>[
              HighlightSelectionFloatingBar(
                activeColor: _lastBrushColor,
                onExplainAi: () {
                  final range =
                      exactHit?.selection ??
                      resolveHighlightSelectionInContent(
                        targetPost.content,
                        selected,
                      );
                  selectableRegionState.hideToolbar();
                  selectableRegionState.clearSelection();
                  _explain(targetPost, selection: range);
                },
                onPickColor: (color) {
                  selectableRegionState.hideToolbar();
                  selectableRegionState.clearSelection();
                  unawaited(
                    _createHighlightFromSelection(
                      color: color,
                      openNoteEditor: false,
                      textOverride: selected,
                      postOverride: targetPost,
                      exactOverride: exactHit?.selection,
                    ),
                  );
                },
                onAnnotate: () {
                  selectableRegionState.hideToolbar();
                  selectableRegionState.clearSelection();
                  unawaited(
                    _createHighlightFromSelection(
                      color: _lastBrushColor,
                      openNoteEditor: true,
                      textOverride: selected,
                      postOverride: targetPost,
                      exactOverride: exactHit?.selection,
                    ),
                  );
                },
                onCopy: () {
                  unawaited(Clipboard.setData(ClipboardData(text: selected)));
                  selectableRegionState.hideToolbar();
                  selectableRegionState.clearSelection();
                  _lastSelectedText = '';
                  _selectionTracker.clearAll();
                },
                onQuote: _supportsPosting
                    ? () {
                        selectableRegionState.hideToolbar();
                        selectableRegionState.clearSelection();
                        _lastSelectedText = '';
                        _selectionTracker.clearAll();
                        _openReplyComposer(
                          targetPost: targetPost,
                          mode: ReplyTargetMode.quote,
                          excerptOverride: selected,
                        );
                      }
                    : null,
                onFindSimilar: () {
                  final at =
                      exactHit?.selection ??
                      resolveHighlightSelectionInContent(
                        targetPost.content,
                        selected,
                      );
                  final block = at == null
                      ? null
                      : targetPost.content.blocks[at.blockIndex];
                  final words = block is TextBlock
                      ? selectedWords(
                          selected,
                          textBlockRawPlainText(block),
                          at!.startOffset,
                        )
                      : selected;
                  selectableRegionState.hideToolbar();
                  selectableRegionState.clearSelection();
                  _lastSelectedText = '';
                  _selectionTracker.clearAll();
                  _findSimilar(
                    TextSeed(
                      threadId: widget.selection.threadId,
                      title: _title,
                      text: words,
                    ),
                  );
                },
              ),
            ],
          );
        }
        return AdaptiveTextSelectionToolbar.buttonItems(
          anchors: selectableRegionState.contextMenuAnchors,
          buttonItems: selectableRegionState.contextMenuButtonItems,
        );
      },
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (notification) {
          // Filters and reflow can clamp pixels without firing _onScroll.
          // Synchronize chrome only, without starting another page request.
          if (notification.depth == 0 &&
              _scrollController.hasClients &&
              _scrollController.position.userScrollDirection ==
                  ScrollDirection.idle) {
            _syncMasthead(_scrollController.offset, userScroll: false);
          }
          return false;
        },
        child: minimapEnabled
            ? scrollView
            : Scrollbar(controller: _scrollController, child: scrollView),
      ),
    );
  }

  Widget _buildReaderFrame(
    BuildContext context,
    DejavuThemeTokens tokens,
    DejavuTypography type,
    Widget canvas, {
    required bool showTitle,
    required bool hideChrome,
    required bool aiEnabled,
    required bool aiPaneOpen,
    required bool minimapEnabled,
    required ReaderMinimapDesktopMode minimapDesktopMode,
    required bool minimapDwellPrefetch,
  }) {
    final handoffState = ref.watch(externalAiHandoffProvider);
    final aiState = ref.watch(aiTaskOrchestratorProvider);
    final mobileSheetOpen =
        !widget.isWide &&
        ref.watch(mobileThreadAiSheetOpenProvider) == widget.selection.threadId;
    final threadStudioVisible = widget.isWide ? aiPaneOpen : mobileSheetOpen;
    final runningThisThreadTask = aiState.runningTaskForThread(
      widget.selection.threadId,
    );
    final unreadThisThreadTask = aiState.unreadCompletedTaskForThread(
      widget.selection.threadId,
    );
    final hasOtherBackgroundTasks =
        aiState.runningTasks.any(
          (t) =>
              !(t.kind.isThreadTask &&
                  t.targetRoute.threadId == widget.selection.threadId),
        ) ||
        aiState.unreadCompletedTasks.any(
          (t) =>
              !(t.kind.isThreadTask &&
                  t.targetRoute.threadId == widget.selection.threadId),
        );
    final hasExternalAiAttention = handoffState.hasAttentionForThread(
      widget.selection.threadId,
    );
    final collapsedExternalAiHint = handoffState.collapsedHintForThread(
      widget.selection.threadId,
    );
    final externalAiTargetsQa =
        handoffState.autoArchived?.threadId == widget.selection.threadId &&
        handoffState.autoArchived?.kind == ExternalHandoffKind.singleFloor;
    final VoidCallback? openExternalAiTarget = externalAiTargetsQa
        ? (widget.onOpenAiQa ?? widget.onOpenAiSummary)
        : widget.onOpenAiSummary;

    final profile = DejavuLayoutProfile.of(context);
    final minimapIsWide =
        widget.isWide && (profile.isDesktopPlatform || profile.isTablet);
    final showTouchFocusToggle =
        widget.isWide && profile.isTouchWide && !profile.usesThreePaneDock;
    final focusExpanded = showTouchFocusToggle
        ? ref.watch(readerFocusExpandedProvider)
        : false;
    final showMinimapOverlay =
        minimapEnabled &&
        !_positioningReply &&
        (_allPosts.isNotEmpty || _minimapCachedPages.isNotEmpty);
    final showDock =
        _supportsPosting &&
        (_replyDockMode == ReplyDockMode.compact ||
            _replyDockMode == ReplyDockMode.expanded);
    final mobileTopSafeInset = MediaQuery.paddingOf(context).top;

    Widget buildMinimapLayer({required double mobileTopInset}) {
      return Positioned.fill(
        child: ValueListenableBuilder(
          valueListenable: _minimapViewport,
          builder: (context, vp, _) {
            final visible = _visiblePosts;
            final newReplies = _newReplies(visible);
            final snapshot = _buildMinimapSnapshot(visible, newReplies);
            return ThreadMinimapOverlay(
              key: _minimapKey,
              snapshot: snapshot,
              isWide: minimapIsWide,
              desktopMode: minimapDesktopMode,
              dwellPrefetchEnabled: minimapDwellPrefetch,
              viewportStartProgress: vp.start,
              viewportEndProgress: vp.end,
              currentPage: vp.currentPage,
              scrollingPulse: _minimapScrollPulse,
              mobileTopInset: mobileTopInset,
              onJump: _handleMinimapJump,
              onDwellPrefetchPage: _handleMinimapDwellPrefetch,
              onOpenSnapshot: _openMinimapUncachedSnapshot,
              onOpenThreadCollections: _openThreadNotesInCollections,
              savedOnlyFilterActive: _filterSavedOnly,
              onToggleSavedOnlyFilter: () =>
                  _setSavedOnlyFilter(!_filterSavedOnly),
              videoFocusActive: _minimapVideoFocus,
              onToggleVideoFocus: () => setState(() {
                _minimapVideoFocus = !_minimapVideoFocus;
                _minimapRevision++;
              }),
              highlightColorFilter: _minimapColorFocus,
              onSelectHighlightColorFilter: (color) => setState(() {
                _minimapColorFocus = color;
                _minimapRevision++;
              }),
              onSelectHighlight: _handleMinimapSelectHighlight,
            );
          },
        ),
      );
    }

    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final toolbarHeight = profile.isPhoneLandscape ? 42.0 : 44.0;
    final showRibbon =
        showTitle && _title.isNotEmpty && !profile.isPhoneLandscape;

    Widget buildToolbar(double width) {
      final compactHeader = !widget.isWide || width < 460;
      final tight =
          width < 360 ||
          (widget.isWide && width < 600) ||
          MediaQuery.textScalerOf(context).scale(14) > 18;
      final iconStyle = tight
          ? IconButton.styleFrom(
              minimumSize: const Size.square(32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: EdgeInsets.zero,
            )
          : null;
      return Container(
        key: const Key('reader_header_toolbar'),
        constraints: BoxConstraints(minHeight: toolbarHeight),
        padding: EdgeInsets.symmetric(
          horizontal: profile.isPhoneLandscape ? 8 : 10,
        ),
        child: Row(
          children: <Widget>[
            if (!widget.isWide && widget.onBack != null) ...<Widget>[
              IconButton(
                tooltip: '返回',
                onPressed: widget.onBack,
                visualDensity: tight
                    ? VisualDensity.standard
                    : VisualDensity.compact,
                style: iconStyle,
                icon: Icon(
                  FLucideIcons.arrowLeft,
                  size: 18,
                  color: tokens.inkPrimary,
                ),
              ),
              const SizedBox(width: 2),
            ],
            if (showTouchFocusToggle) ...<Widget>[
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Tooltip(
                  message: focusExpanded ? '恢复分栏列表' : '全幅专注阅读',
                  child: TactilePress(
                    child: InkWell(
                      key: const Key('reader_focus_expand_btn'),
                      onTap: () {
                        unawaited(HapticFeedback.selectionClick());
                        ref.read(readerFocusExpandedProvider.notifier).toggle();
                      },
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rPill,
                      ),
                      child: AnimatedContainer(
                        duration: DejavuMotion.micro(context),
                        constraints: const BoxConstraints(minHeight: 34),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: focusExpanded
                              ? tokens.accentPrimarySoft
                              : tokens.bgSubtle,
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rPill,
                          ),
                          border: Border.all(
                            color: focusExpanded
                                ? tokens.accentPrimaryBorder
                                : tokens.borderSubtle,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              focusExpanded
                                  ? FLucideIcons.minimize2
                                  : FLucideIcons.maximize2,
                              size: 13,
                              color: focusExpanded
                                  ? tokens.accentPrimary
                                  : tokens.inkSecondary,
                            ),
                            if (width >= 360) ...[
                              const SizedBox(width: 4),
                              Text(
                                focusExpanded ? '分栏' : '全幅',
                                style: type.uiLabel.copyWith(
                                  fontSize: 11.5,
                                  fontWeight: focusExpanded
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                  color: focusExpanded
                                      ? tokens.accentPrimary
                                      : tokens.inkSecondary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
            if (widget.isWide)
              Builder(
                builder: (ctx) {
                  final history = ref.watch(readerHistoryStackProvider);
                  if (history.isEmpty) {
                    return const SizedBox.shrink();
                  }
                  final prev = history.last;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Tooltip(
                      message: '返回原帖：${prev.title} (Alt+←)',
                      child: InkWell(
                        key: const Key('reader_history_back_btn'),
                        onTap: _navigateBackInReaderHistory,
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rXs,
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.accentPrimarySoft,
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rXs,
                            ),
                            border: Border.all(
                              color: tokens.accentPrimaryBorder,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(
                                FLucideIcons.arrowLeft,
                                size: 13,
                                color: tokens.accentPrimary,
                              ),
                              if (!tight) ...[
                                const SizedBox(width: 4),
                                Text(
                                  '返回原帖',
                                  style: type.metaMono.copyWith(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: tokens.accentPrimary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            Expanded(
              child: InkWell(
                key: const Key('reader_page_scrubber_trigger'),
                onTap: _totalPages > 1
                    ? () => _showPageScrubber(context)
                    : null,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                child: SizedBox(
                  height: toolbarHeight,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: tight ? 2 : 6),
                    child: Row(
                      children: [
                        Flexible(
                          child: ValueListenableBuilder(
                            valueListenable: _currentReadingPage,
                            builder: (_, page, _) => FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                '第 $page / $_totalPages 页',
                                style: type.metaMono.copyWith(
                                  fontSize: width < 340 ? 11.5 : 12,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.inkSecondary,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ),
                        if (_totalPages > 1) ...[
                          const SizedBox(width: 3),
                          Icon(
                            FLucideIcons.chevronsUpDown,
                            size: 11,
                            color: tokens.inkMuted,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // Unified view-perspective dropdown capsule (`全部 / 只看楼主 / 仅看收藏楼层 / 只看 TA`)
            if (_allPosts.isNotEmpty ||
                _hasActiveViewFilter ||
                _threadNotes.isNotEmpty) ...<Widget>[
              _ReaderViewFilterChip(
                buttonKey: _viewFilterButtonKey,
                mode: _viewFilterMode,
                compact: compactHeader,
                tight: tight || (_hasActiveViewFilter && width < 440),
                savedCount: _threadNotes.length,
                videoCount: _loadedVideoPostCount,
                authorName: _filterAuthorName,
                onOpenMenu: () => unawaited(_showViewFilterMenu(context)),
                onClear: _clearViewFilter,
              ),
            ],
            // Icon-only Thread Favorite trigger (4D4Y remote sync, zero text label)
            if (ref.read(collectionsStoreProvider).supportsRemoteFavorites)
              Builder(
                builder: (ctx) {
                  final isFav = _favoriteThreadIds.contains(
                    widget.selection.threadId,
                  );
                  final offline =
                      _isOffline ||
                      ref.read(appDependenciesProvider).networkPolicy.isOffline;
                  final label = offline
                      ? '离线时暂不可更改远端收藏'
                      : (isFav ? '取消收藏此主题' : '收藏此主题（同步至 4D4Y）');
                  return EditorialBookmarkIconButton(
                    key: const Key('reader_thread_favorite_btn'),
                    saved: isFav,
                    busy: _favoriteBusy,
                    iconSize: 16,
                    minTargetSize: 34,
                    cutoutColor: tokens.bgSurface,
                    tooltip: label,
                    semanticsLabel: label,
                    onPressed: offline
                        ? null
                        : () => unawaited(_toggleThreadFavoriteRemote(isFav)),
                  );
                },
              ),
            // Live `Aa` Typography Popover / Sheet Trigger
            Tooltip(
              message: '排印与主题设置 (Aa)',
              child: Container(
                key: _typographyButtonKey,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                child: TactilePress(
                  child: InkWell(
                    key: const Key('reader_typography_button'),
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                    onTap: () => unawaited(_showTypographySheet(context)),
                    child: AnimatedContainer(
                      duration: DejavuMotion.micro(context),
                      curve: DejavuMotion.microCurve,
                      constraints: tight
                          ? const BoxConstraints.tightFor(width: 34, height: 34)
                          : null,
                      padding: EdgeInsets.symmetric(
                        horizontal: tight ? 2 : 7,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: _typographySheetOpen
                            ? tokens.accentPrimarySoft
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rSm,
                        ),
                        border: Border.all(
                          color: _typographySheetOpen
                              ? tokens.accentPrimaryBorder
                              : Colors.transparent,
                        ),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'Aa',
                          style: type.uiLabel.copyWith(
                            fontFamily: DejavuFonts.serif,
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: _typographySheetOpen
                                ? tokens.accentPrimary
                                : tokens.inkSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (widget.isWide &&
                aiEnabled &&
                (widget.onToggleAiSummary != null ||
                    widget.onOpenAiSummary != null))
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    EditorialButton(
                      key: const Key('reader_ai_button'),
                      label: compactHeader || tight ? 'AI' : 'AI 摘要',
                      icon: tight ? null : FLucideIcons.sparkles,
                      compact: true,
                      variant: aiPaneOpen
                          ? EditorialButtonVariant.subtle
                          : EditorialButtonVariant.ai,
                      onPressed:
                          widget.onToggleAiSummary ?? widget.onOpenAiSummary,
                    ),
                    if (!aiPaneOpen && hasExternalAiAttention)
                      Positioned(
                        top: -2,
                        right: -2,
                        child: Container(
                          key: const Key('reader_ai_external_dot'),
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: tokens.accentAi,
                            shape: BoxShape.circle,
                            border: Border.all(color: tokens.bgSurface),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            if (widget.isWide)
              IconButton(
                tooltip: '刷新当前页 (R)',
                onPressed: () => unawaited(
                  _loadAnchor(
                    PageNumber(_currentReadingPage.value),
                    force: true,
                  ),
                ),
                visualDensity: tight
                    ? VisualDensity.standard
                    : VisualDensity.compact,
                style: iconStyle,
                icon: Icon(
                  FLucideIcons.refreshCw,
                  size: 15,
                  color: tokens.inkSecondary,
                ),
              ),
            if (widget.isWide && (!compactHeader || profile.isDesktopPlatform))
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
                visualDensity: tight
                    ? VisualDensity.standard
                    : VisualDensity.compact,
                style: iconStyle,
                icon: Icon(
                  FLucideIcons.externalLink,
                  size: 15,
                  color: tokens.inkSecondary,
                ),
              ),
            const SizedBox(width: 2),
            EditorialSearchAnchorButton(
              buttonKey: const Key('reader_find_toggle_btn'),
              active: _findBarOpen,
              hasActiveQuery: _findQuery.trim().isNotEmpty,
              tooltip: '本帖查找 (Ctrl+F)',
              onPressed: () {
                if (_findBarOpen) {
                  _closeFindBar();
                } else {
                  _openFindBar();
                }
              },
            ),
          ],
        ),
      );
    }

    // The minimap reserves the expanded masthead while chrome is hidden.
    // Find and status strips remain on screen and can change independently.
    void measureHeader() {
      if (minimapIsWide) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final head = _mobileHeaderKey.currentContext?.size;
        final strips = _mobileStripsKey.currentContext?.size;
        _measuredMobileHeaderHeight.value = (
          masthead: head?.height ?? _measuredMobileHeaderHeight.value.masthead,
          strips: strips?.height ?? 0.0,
        );
      });
    }

    measureHeader();

    final masthead = LayoutBuilder(
      builder: (context, constraints) {
        return DecoratedBox(
          key: minimapIsWide ? null : _mobileHeaderKey,
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
          ),
          child: Column(
            key: const Key('reader_masthead'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              buildToolbar(constraints.maxWidth),
              if (!profile.isPhoneLandscape)
                _MastheadFade(
                  visible: showRibbon,
                  child: Column(
                    key: const Key('reader_header_title_ribbon'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: SizedBox(
                          height: 1,
                          child: ColoredBox(color: tokens.borderSubtle),
                        ),
                      ),
                      Tooltip(
                        message: _title,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 5, 14, 6),
                          child: Text(
                            _title,
                            style: type.uiLabel.copyWith(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: tokens.inkPrimary,
                              height: 1.25,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );

    final frameColumn = Column(
      children: <Widget>[
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: hideChrome ? _revealChrome : null,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ColoredBox(
                color: tokens.bgSurface,
                child: SafeArea(
                  top: !profile.showDesktopTitleBar,
                  left: !widget.isWide,
                  right: !profile.isDesktopPlatform,
                  bottom: false,
                  child: reduceMotion
                      ? (hideChrome ? const SizedBox.shrink() : masthead)
                      : ClipRect(
                          child: AnimatedSize(
                            duration: DejavuMotion.standard(context),
                            curve: DejavuMotion.standardCurve,
                            alignment: Alignment.topCenter,
                            onEnd: measureHeader,
                            child: _MastheadFade(
                              visible: !hideChrome,
                              child: masthead,
                            ),
                          ),
                        ),
                ),
              ),
              ValueListenableBuilder(
                valueListenable: _readingPosition,
                builder: (_, position, _) =>
                    ReadingProgressHairline(progress: position.progress),
              ),
            ],
          ),
        ),

        NotificationListener<SizeChangedLayoutNotification>(
          onNotification: (_) {
            measureHeader();
            return false;
          },
          child: SizeChangedLayoutNotifier(
            key: minimapIsWide ? null : _mobileStripsKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_findBarOpen)
                  Builder(
                    builder: (context) {
                      final res = _findResult;
                      final hits = res?.hits ?? const <ThreadFloorSearchHit>[];
                      final cachedCount =
                          res?.cachedPagesCount ?? _minimapCachedPages.length;
                      final totalCount = res?.totalPages ?? _totalPages;
                      final status = _findQuery.trim().isEmpty
                          ? '已缓存 $cachedCount/$totalCount 页'
                          : (hits.isEmpty
                                ? '0 处'
                                : '${(_findMatchIndex % hits.length) + 1}/${hits.length}');
                      final notice = (res != null && res.hasUncachedPages)
                          ? '仅检索本帖已缓存 $cachedCount/$totalCount 页（未缓存页不自动抓取，可点「全站搜 ↗」用 4D4Y 全文补充）'
                          : null;
                      return EditorialContextualFindBar(
                        scopeLabel: '本帖',
                        fieldKey: const Key('reader_find_input'),
                        clearKey: const Key('reader_find_clear_btn'),
                        closeKey: const Key('reader_find_close_btn'),
                        promoteKey: const Key('reader_find_promote_global_btn'),
                        controller: _findCtrl,
                        focusNode: _findFocus,
                        query: _findQuery,
                        hintText:
                            '在已缓存 $cachedCount/$totalCount 页中查找正文、图片文字或作者…',
                        statusText:
                            hits.isNotEmpty &&
                                hits[_findMatchIndex % hits.length]
                                        .imageIndex !=
                                    null
                            ? '${hits[_findMatchIndex % hits.length].isLocalImageText ? "图片文字" : "图证"} · $status'
                            : status,
                        secondaryNotice: notice,
                        onChanged: _onFindQueryChanged,
                        onSubmitted: (_) => _stepFindMatch(1),
                        onClear: _clearFindQuery,
                        onClose: _closeFindBar,
                        onPreviousMatch: hits.isEmpty
                            ? null
                            : () => _stepFindMatch(-1),
                        onNextMatch: hits.isEmpty
                            ? null
                            : () => _stepFindMatch(1),
                        onPromoteToGlobalSearch: _promoteFindToGlobalSearch,
                      );
                    },
                  )
                else if (_findQuery.trim().isNotEmpty)
                  EditorialActiveFilterReminderStrip(
                    scopeLabel: '本帖',
                    query: _findQuery.trim(),
                    resultSummary: '${_findResult?.hits.length ?? 0} 处命中',
                    onEdit: _openFindBar,
                    onClear: _clearFindQuery,
                    onPromoteToGlobalSearch: _promoteFindToGlobalSearch,
                  ),
                if ((_errorMessage != null || _replyLandingError != null) &&
                    _allPosts.isNotEmpty)
                  EditorialStatusBanner(
                    message:
                        _isOffline || _replyLandingError is NetworkException
                        ? '离线模式 · 正在阅读本地缓存'
                        : _replyLandingError?.message ?? _errorMessage!,
                    actionLabel: '重试',
                    onAction: () => unawaited(
                      _replyLandingError != null
                          ? _loadSelection(force: true)
                          : _loadAnchor(
                              PageNumber(_currentReadingPage.value),
                              force: true,
                            ),
                    ),
                  ),
                if (_minimapColorFocus != null)
                  _HighlightColorFocusBanner(
                    color: _minimapColorFocus!,
                    matchCount: _threadHighlights
                        .where((h) => h.color == _minimapColorFocus)
                        .length,
                    onClear: () => setState(() {
                      _minimapColorFocus = null;
                      _minimapRevision++;
                    }),
                  ),
                if (_minimapVideoFocus)
                  _VideoFocusBanner(
                    floorCount:
                        _minimapSnapshot?.videoPostCount ??
                        _loadedVideoPostCount,
                    videoCount:
                        _minimapSnapshot?.totalVideoCount ??
                        _loadedVideoPostCount,
                    onClear: () => setState(() {
                      _minimapVideoFocus = false;
                      _minimapRevision++;
                    }),
                  ),
              ],
            ),
          ),
        ),
        // + Mobile/Desktop bottom-docked reply composer constrained to exact canvas height.
        Expanded(
          child: LayoutBuilder(
            builder: (canvasCtx, bodyConstraints) {
              final canvasStack = Stack(
                children: <Widget>[
                  Positioned.fill(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        // When desktop minimap is pinned (`always`), ensure the
                        // centered 680px reading canvas never collides with the
                        // 62px right-edge minimap rail on medium/narrow desktop panes.
                        final needGutter =
                            minimapIsWide &&
                            minimapEnabled &&
                            minimapDesktopMode ==
                                ReaderMinimapDesktopMode.always &&
                            (_allPosts.isNotEmpty ||
                                _minimapCachedPages.isNotEmpty);
                        final rightSafe = profile.isDesktopPlatform
                            ? 0.0
                            : MediaQuery.paddingOf(context).right;
                        final rightSlack =
                            (constraints.maxWidth -
                                rightSafe -
                                DejavuThemeTokens.maxReadingWidth) /
                            2;
                        final rightPad =
                            rightSafe +
                            (needGutter
                                ? math.max(
                                    0.0,
                                    68.0 - math.max(0.0, rightSlack),
                                  )
                                : 0.0);
                        return Padding(
                          padding: EdgeInsets.only(right: rightPad),
                          child: IgnorePointer(
                            ignoring: _positioningReply,
                            child: Opacity(
                              opacity: _positioningReply ? 0 : 1,
                              child: canvas,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  if (_showRefreshedReplies case final showReplies?)
                    Positioned(
                      top: 8,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: EditorialButton(
                          label: '查看最新回复',
                          compact: true,
                          onPressed: showReplies,
                        ),
                      ),
                    ),
                  if (_positioningReply)
                    Positioned.fill(child: _buildSkeletonCanvas(tokens, type)),

                  // Jump-Back Context Pill (`← 返回 #X 楼`) + Return-to-Collections / Return-to-Daily Pill + Mobile Return-to-AI Pill
                  if (_jumpBackOrigin != null ||
                      _showReturnToCollections ||
                      _showReturnToDaily)
                    Positioned(
                      left: 16,
                      bottom: widget.isWide ? 18 : 74,
                      child: SafeArea(
                        top: false,
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: <Widget>[
                            if (_showReturnToDaily)
                              EditorialFloatingPill(
                                key: const Key('reader_return_daily_pill'),
                                icon: FLucideIcons.arrowLeft,
                                label: '返回日报',
                                accentColor: tokens.accentPrimary,
                                onTap: () {
                                  setState(() => _showReturnToDaily = false);
                                  ref
                                      .read(activeNavTabProvider.notifier)
                                      .set(1);
                                  if (!widget.isWide && widget.onBack != null) {
                                    widget.onBack!();
                                  }
                                },
                                onDismiss: () =>
                                    setState(() => _showReturnToDaily = false),
                              ),
                            if (_showReturnToCollections)
                              EditorialFloatingPill(
                                key: const Key(
                                  'reader_return_collections_pill',
                                ),
                                icon: FLucideIcons.arrowLeft,
                                label: '返回收藏',
                                accentColor: tokens.accentPrimary,
                                onTap: () {
                                  setState(
                                    () => _showReturnToCollections = false,
                                  );
                                  ref
                                      .read(meWorkspaceSectionProvider.notifier)
                                      .set(MeWorkspaceSection.collections);
                                  ref
                                      .read(activeNavTabProvider.notifier)
                                      .set(2);
                                  if (!widget.isWide && widget.onBack != null) {
                                    widget.onBack!();
                                  }
                                },
                                onDismiss: () => setState(
                                  () => _showReturnToCollections = false,
                                ),
                              ),
                            if (_jumpBackOrigin != null)
                              EditorialFloatingPill(
                                key: const Key('reader_jump_back_pill'),
                                icon: FLucideIcons.undo2,
                                label: _jumpBackOrigin!.floor != null
                                    ? '返回 #${_jumpBackOrigin!.floor} 楼'
                                    : '返回刚才楼层',
                                accentColor: tokens.accentPrimary,
                                onTap: () =>
                                    unawaited(_returnToJumpBackOrigin()),
                                onDismiss: () {
                                  _jumpBackTimer?.cancel();
                                  setState(() => _jumpBackOrigin = null);
                                },
                              ),
                            if (!widget.isWide &&
                                _jumpBackOrigin != null &&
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

                  // Non-intrusive dark-ink bookmark toast pill (clears bottom dock & jump-back pill)
                  if (_bookmarkToast != null)
                    Positioned(
                      left: 16,
                      right: widget.isWide ? 80 : 16,
                      bottom: widget.isWide
                          ? (_jumpBackOrigin != null ||
                                    _showReturnToCollections ||
                                    _showReturnToDaily
                                ? 62
                                : 18)
                          : (hideChrome
                                ? (_jumpBackOrigin != null ||
                                          _showReturnToCollections ||
                                          _showReturnToDaily
                                      ? 72
                                      : 22)
                                : (_jumpBackOrigin != null ||
                                          _showReturnToCollections ||
                                          _showReturnToDaily
                                      ? 122
                                      : 78)),
                      child: SafeArea(
                        top: false,
                        child: Center(
                          child: _ReaderBookmarkToastPill(
                            key: const Key('reader_bookmark_toast'),
                            message: _bookmarkToast!.message,
                            primaryLabel: _bookmarkToast!.primaryLabel,
                            onPrimary: _bookmarkToast!.onPrimary,
                            secondaryLabel: _bookmarkToast!.secondaryLabel,
                            onSecondary: _bookmarkToast!.onSecondary,
                          ),
                        ),
                      ),
                    ),

                  // Soft bottom scrim behind mobile thumb-zone dock (hidden while IME is open)
                  if (!widget.isWide &&
                      MediaQuery.viewInsetsOf(context).bottom <= 40 &&
                      _replyDockMode != ReplyDockMode.compact &&
                      _replyDockMode != ReplyDockMode.expanded)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: AnimatedOpacity(
                        duration: DejavuMotion.standard(context),
                        opacity: hideChrome ? 0.0 : 1.0,
                        child: const BottomChromeScrim(
                          height: _mobileScrimHeight,
                        ),
                      ),
                    ),

                  // Restrained single-line pill above floating dock when external
                  // AI reply returned while the AI sheet / pane is collapsed.
                  if (collapsedExternalAiHint != null &&
                      openExternalAiTarget != null &&
                      aiEnabled &&
                      (!widget.isWide || !aiPaneOpen))
                    Positioned(
                      right: 16,
                      bottom: widget.isWide ? 18 : 74,
                      child: SafeArea(
                        top: false,
                        child: EditorialFloatingPill(
                          key: const Key('reader_external_ai_return_pill'),
                          icon: FLucideIcons.sparkles,
                          label: collapsedExternalAiHint,
                          accentColor: tokens.accentAi,
                          onTap: openExternalAiTarget,
                        ),
                      ),
                    ),

                  // Unified Mobile Thumb-Zone Bottom Dock:
                  // Left = Compact Companion Pill for OTHER background AI tasks
                  //        (never duplicates this thread's task);
                  // Right = Floor Stepper `[↓]` + `[✦ AI 摘要]` capsule.
                  // Sharing a single `Row` guarantees zero overlap at 320dp + 1.5x.
                  if (!widget.isWide &&
                      MediaQuery.viewInsetsOf(context).bottom <= 40 &&
                      _replyDockMode != ReplyDockMode.compact &&
                      _replyDockMode != ReplyDockMode.expanded)
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 0,
                      child: AnimatedSlide(
                        duration: DejavuMotion.standard(context),
                        curve: DejavuMotion.standardCurve,
                        offset: hideChrome ? const Offset(0, 1) : Offset.zero,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: SafeArea(
                            top: false,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: <Widget>[
                                if (hasOtherBackgroundTasks &&
                                    !aiState.pillCollapsed)
                                  Expanded(
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: LayoutBuilder(
                                        builder: (ctx, constraints) {
                                          final availW = constraints.maxWidth
                                              .clamp(0.0, 220.0);
                                          if (availW < 76) {
                                            return const SizedBox.shrink();
                                          }
                                          return AiCompanionPill(
                                            excludeThreadId:
                                                widget.selection.threadId,
                                            compactReaderDock: true,
                                            maxWidth: availW,
                                            onNavigateTask: (task) => ref
                                                .read(
                                                  aiTaskNavigationHandleProvider,
                                                )
                                                .navigateToTask
                                                ?.call(task),
                                            onOpenQueue: () => ref
                                                .read(
                                                  aiTaskNavigationHandleProvider,
                                                )
                                                .openQueueSheet
                                                ?.call(),
                                          );
                                        },
                                      ),
                                    ),
                                  )
                                else
                                  const Spacer(),
                                if (hasOtherBackgroundTasks &&
                                    !aiState.pillCollapsed)
                                  const SizedBox(width: 8),
                                _MobileReaderCapsule(
                                  showReplyButton: _supportsPosting,
                                  hasDraft: _threadDraft?.hasContent ?? false,
                                  onReply: () => _openReplyComposer(),
                                  showAiButton:
                                      aiEnabled &&
                                      widget.onOpenAiSummary != null,
                                  showAiAttentionDot: hasExternalAiAttention,
                                  runningAiTask: threadStudioVisible
                                      ? null
                                      : runningThisThreadTask,
                                  unreadCompletedAiTask: threadStudioVisible
                                      ? null
                                      : unreadThisThreadTask,
                                  onNextFloor: () => _stepFloor(1),
                                  onPreviousFloor: () => _stepFloor(-1),
                                  onOpenAiSummary: () {
                                    final activeTarget =
                                        runningThisThreadTask ??
                                        unreadThisThreadTask;
                                    if (activeTarget != null &&
                                        activeTarget.targetRoute.openQaTab &&
                                        widget.onOpenAiQa != null) {
                                      widget.onOpenAiQa!();
                                    } else {
                                      (openExternalAiTarget ??
                                              widget.onOpenAiSummary)
                                          ?.call();
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),

                  // Desktop A2 Floating Pen Pill (resting or minimized draft capsule)
                  if (widget.isWide &&
                      _supportsPosting &&
                      (_replyDockMode == ReplyDockMode.resting ||
                          _replyDockMode == ReplyDockMode.minimized))
                    Positioned(
                      left: 20,
                      right:
                          (minimapIsWide && minimapEnabled ? 76.0 : 20.0) +
                          (profile.isDesktopPlatform
                              ? 0.0
                              : MediaQuery.paddingOf(context).right),
                      bottom: 20,
                      child: AnimatedSlide(
                        duration: DejavuMotion.standard(context),
                        curve: DejavuMotion.standardCurve,
                        offset: (profile.isPhoneLandscape && hideChrome)
                            ? const Offset(0, 2.2)
                            : Offset.zero,
                        child: SafeArea(
                          top: false,
                          left: false,
                          right: false,
                          bottom: !profile.isDesktopPlatform,
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            heightFactor: 1.0,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                maxWidth: DejavuThemeTokens.maxReadingWidth,
                              ),
                              child: Align(
                                alignment: Alignment.bottomRight,
                                heightFactor: 1.0,
                                child: _DesktopReplyFloatingPill(
                                  draft: _threadDraft,
                                  minimized:
                                      _replyDockMode == ReplyDockMode.minimized,
                                  onTap: () => _openReplyComposer(),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),

                  // Macro-Spine + B3 Inline Magnifier Minimap Navigator (`S1 + 随镜收缩`)
                  // On wide desktop, mount inside the canvas stack; on mobile,
                  // mount at the outer frame stack (unless reply dock is open)
                  // so auto-hiding the header bar never shifts the minimap vertically.
                  if (showMinimapOverlay && (minimapIsWide || showDock))
                    buildMinimapLayer(mobileTopInset: 0.0),
                ],
              );
              return Column(
                children: <Widget>[
                  Expanded(child: canvasStack),
                  if (showDock)
                    // Keyboard insets can shrink the canvas faster than the
                    // animated height of the dock. Bound every frame.
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: bodyConstraints.maxHeight,
                      ),
                      child: _buildDockedReplyComposer(
                        canvasCtx,
                        tokens,
                        type,
                        availableBodyHeight: bodyConstraints.maxHeight,
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );

    return ColoredBox(
      color: tokens.bgCanvas,
      child: Stack(
        children: <Widget>[
          frameColumn,
          if (showMinimapOverlay && !minimapIsWide && !showDock)
            ValueListenableBuilder(
              valueListenable: _measuredMobileHeaderHeight,
              builder: (_, height, _) => buildMinimapLayer(
                mobileTopInset:
                    mobileTopSafeInset + height.masthead + 2 + height.strips,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDockedReplyComposer(
    BuildContext context,
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required double availableBodyHeight,
  }) {
    final media = MediaQuery.of(context);
    final isExpanded = _replyDockMode == ReplyDockMode.expanded;
    final boardId = _boardId.isNotEmpty
        ? _boardId
        : (widget.selection.boardId ?? '2');
    final boardName = ref.read(boardCatalogProvider).label(boardId);

    final profile = DejavuLayoutProfile.of(context);
    final useCompactTouchDock =
        !widget.isWide || profile.prefersFullscreenCompactModals;
    if (useCompactTouchDock) {
      return MobileReplyDock(
        availableBodyHeight: availableBodyHeight,
        isWide: widget.isWide,
        isExpanded: isExpanded,
        onExpand: () => setState(() => _replyDockMode = ReplyDockMode.expanded),
        onCollapse: () => setState(
          () => _replyDockMode = isExpanded
              ? ReplyDockMode.compact
              : ReplyDockMode.resting,
        ),
        child: EditorialComposerWorkspace(
          key: _composerKey,
          kind: ComposeDraftKind.reply,
          boardId: boardId,
          boardName: boardName,
          threadId: widget.selection.threadId,
          threadTitle: _title,
          initialDraft: _threadDraft,
          initialTarget: _pendingReplyTarget,
          initialTargetMode: _pendingReplyMode,
          compact: !isExpanded,
          isMobile: true,
          allowSplit: false,
          isExpanded: isExpanded,
          onDraftSaved: (saved) {
            if (mounted) _threadDraft = saved;
          },
          onToggleExpand: () => setState(() {
            _replyDockMode = isExpanded
                ? ReplyDockMode.compact
                : ReplyDockMode.expanded;
          }),
          onClose: () => setState(() => _replyDockMode = ReplyDockMode.resting),
          onSubmitted: (res) => unawaited(_handleReplySubmitted(res)),
        ),
      );
    }
    // Desktop: Scheme A bottom-docked writing studio (compact or draggable split height)
    final availCap = availableBodyHeight.isFinite
        ? math.max(140.0, availableBodyHeight * 0.78)
        : 560.0;
    final maxH = math.min(
      availCap,
      (media.size.height * 0.65).clamp(160.0, 560.0),
    );
    final minH = math.min(260.0, maxH);
    final dockHeight = isExpanded ? _desktopDockHeight.clamp(minH, maxH) : null;

    return Container(
      key: const Key('desktop_reply_dock'),
      height: dockHeight,
      constraints: BoxConstraints(
        maxHeight: math.min(availableBodyHeight, maxH),
      ),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(
          top: BorderSide(
            color: tokens.isDark ? tokens.borderStrong : tokens.borderSubtle,
          ),
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: tokens.floatingShadowColor,
            blurRadius: tokens.isDark ? 24 : 16,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: Stack(
        children: <Widget>[
          if (tokens.isDark)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 1,
              child: ColoredBox(color: tokens.floatingTopHighlight),
            ),
          SafeArea(
            top: false,
            left: false,
            right: !profile.isDesktopPlatform,
            bottom: !profile.isDesktopPlatform && media.viewInsets.bottom == 0,
            child: Column(
              mainAxisSize: isExpanded ? MainAxisSize.max : MainAxisSize.min,
              children: <Widget>[
                // Precision 8px vertical resize drag handle
                MouseRegion(
                  cursor: SystemMouseCursors.resizeRow,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onVerticalDragUpdate: (details) {
                      setState(() {
                        if (_replyDockMode == ReplyDockMode.compact) {
                          _replyDockMode = ReplyDockMode.expanded;
                          _desktopDockHeight = math.min(300.0, maxH);
                        }
                        _desktopDockHeight =
                            (_desktopDockHeight - details.delta.dy).clamp(
                              math.min(240.0, maxH),
                              maxH,
                            );
                      });
                    },
                    child: SizedBox(
                      height: 8,
                      child: Center(
                        child: Container(
                          width: 32,
                          height: 3,
                          decoration: BoxDecoration(
                            color: tokens.borderStrong.withValues(alpha: 0.7),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Flexible(
                  fit: isExpanded ? FlexFit.tight : FlexFit.loose,
                  child: EditorialComposerWorkspace(
                    key: _composerKey,
                    kind: ComposeDraftKind.reply,
                    boardId: boardId,
                    boardName: boardName,
                    threadId: widget.selection.threadId,
                    threadTitle: _title,
                    initialDraft: _threadDraft,
                    initialTarget: _pendingReplyTarget,
                    initialTargetMode: _pendingReplyMode,
                    compact: !isExpanded,
                    isMobile: false,
                    allowSplit: isExpanded && media.size.width >= 900,
                    isExpanded: isExpanded,
                    onDraftSaved: (saved) {
                      if (mounted) _threadDraft = saved;
                    },
                    onMinimize: () => setState(
                      () => _replyDockMode = ReplyDockMode.minimized,
                    ),
                    onToggleExpand: () {
                      if (isExpanded) {
                        // The modal is a new composer: an upload would end.
                        if (_composerKey.currentState?.isUploading ?? false) {
                          return;
                        }
                        unawaited(_openReplyFullModal());
                      } else {
                        setState(() => _replyDockMode = ReplyDockMode.expanded);
                      }
                    },
                    onClose: () =>
                        setState(() => _replyDockMode = ReplyDockMode.resting),
                    onSubmitted: (res) => unawaited(_handleReplySubmitted(res)),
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
    // Reserve the full thumb dock even during auto-hide. Changing the extent
    // as chrome returns would move the last floor and cover the page action.
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final bottom = widget.isWide
        ? 48.0
        : keyboard > 40
        ? 48 + keyboard * .45
        : _mobileScrimHeight + MediaQuery.paddingOf(context).bottom;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: DejavuThemeTokens.maxReadingWidth,
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, bottom),
          child: Center(
            child: _checkingReplies
                ? Text(
                    '正在检查新回复…',
                    style: type.metaMono.copyWith(color: tokens.inkMuted),
                  )
                : hasMore
                ? (_loadingPages.contains(_maxLoadedPage + 1)
                      ? const EditorialPulseSkeleton(width: 150, height: 18)
                      : EditorialButton(
                          label: '加载下一页（第 ${_maxLoadedPage + 1} 页）',
                          compact: true,
                          variant: EditorialButtonVariant.subtle,
                          onPressed: _loadNextPage,
                        ))
                : _buildThreadEnd(tokens, type, bottom),
          ),
        ),
      ),
    );
  }

  Widget _buildThreadEnd(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    double bottom,
  ) {
    final label = '全帖完 · 共 $_totalPages 页';
    if (_saysLittle) {
      return Text(
        '— $label —',
        style: type.metaMono.copyWith(color: tokens.inkMuted),
      );
    }
    // Its rows are buttons, not words of the thread to mark or quote.
    return SelectionContainer.disabled(
      child: SimilarThreadsFooter(
        threadId: widget.selection.threadId,
        title: _title,
        endLabel: label,
        bottomInset: bottom,
        onOpen: _peekSimilarThread,
        onShowAll: () => _findSimilar(
          ThreadSeed(threadId: widget.selection.threadId, title: _title),
        ),
      ),
    );
  }

  (Post, String, bool)? _littleSaid;

  /// Threads such as 「已解决」 have nothing to compare.
  bool get _saysLittle {
    final opening = _loadedPages[1]?.firstOrNull;
    if (opening == null) return false;
    final known = _littleSaid;
    if (known != null && identical(known.$1, opening) && known.$2 == _title) {
      return known.$3;
    }
    final little = semanticSaysLittle(_title, opening.content);
    _littleSaid = (opening, _title, little);
    return little;
  }

  void _peekSimilarThread(SimilarThread thread) {
    final hit = thread.card.hit;
    final summary = thread.summary;
    unawaited(
      openResolvedForumLink(
        context,
        ref,
        ThreadLinkTarget(
          canonicalUri: ref
              .read(forumAdapterProvider)
              .threadWebUri(hit.threadId!, postId: hit.postId),
          threadId: hit.threadId!,
          postId: hit.postId,
        ),
        currentThreadId: widget.selection.threadId,
        targetFloor: hit.floor,
        pushOrigin: widget.isWide ? _currentHistoryEntry() : null,
        onOpenThreadOverride: widget.onOpenThread,
        sourceLabel: '相似主题',
        cachedMeta: summary == null
            ? null
            : CachedThreadLinkMeta(
                threadId: summary.id,
                title: summary.title,
                boardId: summary.boardId,
                authorName: summary.authorName,
                replyCount: summary.replyCount,
              ),
        imageWidgetBuilder: widget.imageWidgetBuilder,
        galleryImageBuilder: widget.galleryImageBuilder,
      ),
    );
  }

  /// Opens the search page with [seed]. On the desktop a result replaces this
  /// thread, so the way back is handed over.
  void _findSimilar(SemanticSeed seed) => ref
      .read(globalSearchLauncherProvider)
      .openSimilar
      ?.call(seed, from: widget.isWide ? _currentHistoryEntry() : null);

  VoidCallback? _findSimilarTo(Post post) => post.isDeleted
      ? null
      : () => _findSimilar(
          post.floor == 1
              ? ThreadSeed(threadId: widget.selection.threadId, title: _title)
              : FloorSeed(
                  threadId: widget.selection.threadId,
                  title: _title,
                  postId: post.id,
                  floor: post.floor,
                ),
        );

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
              ref.watch(boardCatalogProvider).label(_boardId).toUpperCase(),
              style: type.microCaps.copyWith(color: tokens.accentPrimary),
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

  Rect? _measureTypographyAnchorRect() {
    final anchorCtx = _typographyButtonKey.currentContext;
    if (anchorCtx == null) return null;
    final box = anchorCtx.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    final origin = box.localToGlobal(Offset.zero);
    return origin & box.size;
  }

  Future<void> _showTypographySheet(BuildContext context) async {
    if (_typographySheetOpen) return;
    final anchorRect = _measureTypographyAnchorRect();
    setState(() => _typographySheetOpen = true);
    try {
      await showEditorialTypographySheet(
        context,
        anchorRect: anchorRect,
        onOpenAppearanceSettings: widget.onOpenAppearanceSettings,
      );
    } finally {
      if (mounted) {
        setState(() => _typographySheetOpen = false);
      }
    }
  }

  String? _pageFloorRange(int page) {
    final floors = _loadedPages[page];
    final first = floors?.firstOrNull?.floor;
    final last = floors?.lastOrNull?.floor;
    if (first != null && last != null) return '#$first – #$last 楼';

    // Use an observed page boundary. The last page can be shorter.
    int? perPage;
    for (final entry in _loadedPages.entries) {
      final start = entry.value.firstOrNull?.floor;
      if (entry.key > 1 &&
          start != null &&
          start > 1 &&
          (start - 1) % (entry.key - 1) == 0) {
        perPage = (start - 1) ~/ (entry.key - 1);
        break;
      }
      if (entry.key == 1 && start == 1 && _totalPages > 1) {
        perPage = entry.value.lastOrNull?.floor;
      }
    }
    if (perPage == null || perPage <= 0) return null;
    final start = (page - 1) * perPage + 1;
    final replies = widget.selection.replyCount;
    final total =
        _loadedPages[_totalPages]?.lastOrNull?.floor ??
        (replies == null ? null : replies + 1);
    if (total != null && start > total) return null;
    if (total == null && page == _totalPages) return '约从 #$start 楼开始';
    final end = total == null
        ? page * perPage
        : math.min(page * perPage, total);
    return '约 #$start – #$end 楼';
  }

  Future<void> _showPageScrubber(BuildContext context) =>
      showHapticPageScrubberSheet(
        context,
        currentPage: _currentReadingPage.value,
        loadedPages: _loadedPages.keys,
        totalPages: _totalPages,
        floorRange: _pageFloorRange,
        onJumpToPage: (page) => _navigateToPage(PageNumber(page)),
        onJumpToLastPage: () => _navigateToPage(const LastPage()),
      );
}

/// Inline bookmark attached to the first visible floor of the previous visit.
class _LastReadMarker extends StatelessWidget {
  const _LastReadMarker({super.key, this.page});

  final int? page;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final label = page == null ? '上次读到这里' : '上次读到这里 · 第 $page 页';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
      child: Row(
        children: [
          ClipPath(
            clipper: const _BookmarkClipper(),
            child: ColoredBox(
              color: tokens.accentPrimary,
              child: const SizedBox(width: 8, height: 12),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: DejavuTypography.of(
              context,
            ).uiLabel.copyWith(fontSize: 12, color: tokens.inkSecondary),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: ColoredBox(
              color: tokens.borderSubtle,
              child: const SizedBox(height: 1),
            ),
          ),
        ],
      ),
    );
  }
}

class _BookmarkClipper extends CustomClipper<Path> {
  const _BookmarkClipper();

  @override
  Path getClip(Size size) => Path()
    ..lineTo(size.width, 0)
    ..lineTo(size.width, size.height)
    ..lineTo(size.width / 2, size.height * .74)
    ..lineTo(0, size.height)
    ..close();

  @override
  bool shouldReclip(_BookmarkClipper oldClipper) => false;
}

class _NewRepliesDivider extends StatelessWidget {
  const _NewRepliesDivider({super.key, required this.countLabel, this.page});

  final String countLabel;
  final int? page;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final accent = tokens.accentPrimary;
    final lineColor = accent.withValues(alpha: tokens.isDark ? 0.34 : 0.28);
    final metaColor = adaptForumColor(
      tokens.inkMuted,
      tokens.bgCanvas,
      minContrast: 4.5,
    );
    final pageText = page == null ? '' : ' · 第 $page 页';
    Widget rule(List<Color> colors) => Expanded(
      child: DecoratedBox(
        decoration: BoxDecoration(gradient: LinearGradient(colors: colors)),
        child: const SizedBox(height: 1),
      ),
    );

    return Semantics(
      label: '以下为新回复，$countLabel$pageText',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
        child: LayoutBuilder(
          builder: (context, constraints) => Row(
            children: [
              rule([Colors.transparent, lineColor]),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: math.max(0.0, constraints.maxWidth - 32),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: accent,
                          shape: BoxShape.circle,
                        ),
                        child: const SizedBox.square(dimension: 5),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '新回复',
                                style: type.uiLabel.copyWith(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: accent,
                                  letterSpacing: 0.3,
                                ),
                              ),
                              TextSpan(
                                text: ' · $countLabel$pageText',
                                style: type.metaMono.copyWith(
                                  fontSize: 11,
                                  color: metaColor,
                                ),
                              ),
                            ],
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              rule([lineColor, Colors.transparent]),
            ],
          ),
        ),
      ),
    );
  }
}

/// Book-style folio divider separating appended pages without jarring seams.
class _BookFolioDivider extends StatelessWidget {
  const _BookFolioDivider({
    super.key,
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
              Expanded(child: Container(height: 1, color: tokens.borderSubtle)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  label,
                  style: type.metaMono.copyWith(
                    fontSize: 11,
                    color: tokens.inkMuted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Expanded(child: Container(height: 1, color: tokens.borderSubtle)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Desktop A2 resting / minimized floating pen capsule aligned to the bottom-right
/// of the 680px reading canvas (avoiding minimap rail).
class _DesktopReplyFloatingPill extends StatelessWidget {
  const _DesktopReplyFloatingPill({
    required this.onTap,
    this.draft,
    this.minimized = false,
  });

  final ComposeDraft? draft;
  final bool minimized;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final hasDraft = draft != null && draft!.hasContent;
    final label = hasDraft
        ? '继续草稿 · ${draft!.bodyCharCount}字'
              '${draft!.attachments.isNotEmpty ? ' · ${draft!.attachments.length}图' : ''}'
        : (minimized ? '展开回复' : '写回复');

    return TactilePress(
      child: Tooltip(
        message: '打开回复书写坞 (Shift+R)',
        child: DejavuSurface(
          elevated: true,
          borderRadius: DejavuThemeTokens.rPill,
          color: tokens.bgSurface,
          borderColor: hasDraft
              ? tokens.accentPrimaryBorder
              : tokens.borderStrong,
          child: InkWell(
            key: const Key('desktop_reply_floating_pill'),
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (hasDraft) ...<Widget>[
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: tokens.accentPrimary,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                  ] else ...<Widget>[
                    Icon(
                      FLucideIcons.penLine,
                      size: 14,
                      color: tokens.accentPrimary,
                    ),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    label,
                    style: (hasDraft ? type.metaMono : type.uiLabel).copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.inkPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// M2 unified mobile thumb-zone capsule: `[✎ 回复 | ↓ | ✦ AI]` (or `[↓ | ✦ AI]`
/// when posting is unavailable), zero-overflow even at 320dp + 1.5x text scale.
class _MobileReaderCapsule extends StatelessWidget {
  const _MobileReaderCapsule({
    required this.showAiButton,
    required this.onNextFloor,
    required this.onPreviousFloor,
    this.showReplyButton = false,
    this.hasDraft = false,
    this.onReply,
    this.showAiAttentionDot = false,
    this.runningAiTask,
    this.unreadCompletedAiTask,
    this.onOpenAiSummary,
  });

  final bool showReplyButton;
  final bool hasDraft;
  final VoidCallback? onReply;
  final bool showAiButton;
  final bool showAiAttentionDot;
  final AiManagedTask? runningAiTask;
  final AiManagedTask? unreadCompletedAiTask;
  final VoidCallback onNextFloor;
  final VoidCallback onPreviousFloor;
  final VoidCallback? onOpenAiSummary;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final media = MediaQuery.of(context);
    final ultraCompact =
        media.size.width < 360 || media.textScaler.scale(14) > 18;
    final isRunning = runningAiTask != null;
    final isReady = !isRunning && unreadCompletedAiTask != null;
    final aiBg = isReady ? tokens.semanticPositive : tokens.accentAi;
    final String aiLabel;
    if (isRunning) {
      final ratio = runningAiTask!.stepRatioLabel;
      final prefix = runningAiTask!.kind == AiTaskKind.threadQa ? '追问中' : '总结中';
      aiLabel = ratio.isNotEmpty ? '$prefix $ratio' : prefix;
    } else if (isReady) {
      aiLabel = unreadCompletedAiTask!.kind == AiTaskKind.threadQa
          ? '回答已就绪'
          : '摘要已就绪';
    } else {
      aiLabel = (showReplyButton && ultraCompact) ? 'AI' : 'AI 摘要';
    }
    final hasLeftReply = showReplyButton && onReply != null;

    return DejavuSurface(
      elevated: true,
      borderRadius: DejavuThemeTokens.rPill,
      color: tokens.bgSurface,
      borderColor: tokens.borderStrong,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (hasLeftReply) ...<Widget>[
            Tooltip(
              message: hasDraft ? '继续回复草稿' : '写回复',
              child: TactilePress(
                child: InkWell(
                  key: const Key('mobile_reply_pill'),
                  onTap: onReply,
                  borderRadius: const BorderRadius.horizontal(
                    left: Radius.circular(DejavuThemeTokens.rPill),
                    right: Radius.zero,
                  ),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      ultraCompact ? 10 : 12,
                      10,
                      ultraCompact ? 9 : 11,
                      10,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Stack(
                          clipBehavior: Clip.none,
                          children: <Widget>[
                            Icon(
                              FLucideIcons.penLine,
                              size: 14.5,
                              color: tokens.accentPrimary,
                            ),
                            if (hasDraft)
                              Positioned(
                                right: -3,
                                top: -3,
                                child: Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: tokens.accentPrimary,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: tokens.bgSurface,
                                      width: 1,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        if (!ultraCompact) ...<Widget>[
                          const SizedBox(width: 5),
                          Text(
                            '回复',
                            style: type.uiLabel.copyWith(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: tokens.inkPrimary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Container(width: 1, height: 18, color: tokens.borderSubtle),
          ],
          Tooltip(
            message: '下一楼（长按上一楼）',
            child: TactilePress(
              child: InkWell(
                key: const Key('mobile_floor_stepper'),
                onTap: onNextFloor,
                onLongPress: onPreviousFloor,
                borderRadius: BorderRadius.horizontal(
                  left: hasLeftReply
                      ? Radius.zero
                      : const Radius.circular(DejavuThemeTokens.rPill),
                  right: showAiButton
                      ? Radius.zero
                      : const Radius.circular(DejavuThemeTokens.rPill),
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    hasLeftReply ? 10 : 13,
                    10,
                    showAiButton ? 10 : 13,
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
            Container(width: 1, height: 18, color: tokens.borderSubtle),
            TactilePress(
              child: Material(
                color: aiBg,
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
                    padding: EdgeInsets.fromLTRB(
                      ultraCompact ? 9 : 12,
                      10,
                      ultraCompact ? 11 : 14,
                      10,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (isRunning)
                          AiStatusBreathingDot(
                            key: const Key('mobile_ai_running_dot'),
                            running: true,
                            size: 6,
                            color: tokens.inkOnAccent,
                          )
                        else
                          Icon(
                            FLucideIcons.sparkles,
                            size: 14,
                            color: tokens.inkOnAccent,
                          ),
                        const SizedBox(width: 5),
                        Text(
                          aiLabel,
                          style: (isRunning ? type.metaMono : type.uiLabel)
                              .copyWith(
                                color: tokens.inkOnAccent,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        if (!isRunning &&
                            !isReady &&
                            showAiAttentionDot) ...<Widget>[
                          const SizedBox(width: 5),
                          Container(
                            key: const Key('mobile_ai_external_dot'),
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: tokens.inkOnAccent,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ],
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

Future<void> _showFloorContextMenu(
  BuildContext context,
  Offset globalPos, {
  VoidCallback? onReplyFloor,
  VoidCallback? onQuoteFloor,
  VoidCallback? onEditFloor,
  bool isFirstPost = false,
  required VoidCallback? onAskFloor,
  required VoidCallback? onFindSimilar,
  required VoidCallback onCopyPlainText,
  required VoidCallback onCopyPostLink,
  required VoidCallback onOpenPostInBrowser,
  VoidCallback? onReportFloorIssue,
  bool isBookmarked = false,
  bool hasNote = false,
  VoidCallback? onAddBookmark,
  VoidCallback? onEditNote,
  VoidCallback? onRemoveBookmark,
}) async {
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
  if (overlay == null) return;
  final choice = await showMenu<String>(
    context: context,
    popUpAnimationStyle: AnimationStyle.noAnimation,
    position: RelativeRect.fromRect(
      Rect.fromLTWH(globalPos.dx, globalPos.dy, 1, 1),
      Offset.zero & overlay.size,
    ),
    items: <PopupMenuEntry<String>>[
      if (onReplyFloor != null)
        const PopupMenuItem<String>(value: 'reply', child: Text('回复此楼')),
      if (onQuoteFloor != null)
        const PopupMenuItem<String>(value: 'quote', child: Text('引用此楼')),
      if (onEditFloor != null)
        PopupMenuItem<String>(
          value: 'edit_post',
          child: Text(isFirstPost ? '编辑此主题' : '编辑此楼'),
        ),
      if (isBookmarked) ...<PopupMenuEntry<String>>[
        if (onEditNote != null)
          PopupMenuItem<String>(
            value: 'edit_note',
            child: Text(hasNote ? '编辑此楼批注' : '写一句批注'),
          ),
        if (onRemoveBookmark != null)
          const PopupMenuItem<String>(
            value: 'remove_bookmark',
            child: Text('取消收楼'),
          ),
      ] else if (onAddBookmark != null)
        const PopupMenuItem<String>(
          value: 'add_bookmark',
          child: Text('收楼为本机快照'),
        ),
      if (onAskFloor != null)
        const PopupMenuItem<String>(
          value: 'ask_ai',
          child: Text('✦ 问 AI 解读本楼'),
        ),
      if (onFindSimilar != null)
        PopupMenuItem<String>(
          value: 'similar',
          child: Text(isFirstPost ? '找相似的主题' : '找与本楼相似的帖子'),
        ),
      const PopupMenuItem<String>(value: 'copy_text', child: Text('复制本楼纯文本')),
      const PopupMenuItem<String>(value: 'copy_link', child: Text('复制原楼链接')),
      const PopupMenuItem<String>(value: 'browser', child: Text('在浏览器中打开本楼')),
      if (onReportFloorIssue != null)
        const PopupMenuItem<String>(
          value: 'report_issue',
          child: Text('反馈本楼问题'),
        ),
    ],
  );
  switch (choice) {
    case 'reply':
      onReplyFloor?.call();
    case 'quote':
      onQuoteFloor?.call();
    case 'edit_post':
      onEditFloor?.call();
    case 'add_bookmark':
      onAddBookmark?.call();
    case 'edit_note':
      onEditNote?.call();
    case 'remove_bookmark':
      onRemoveBookmark?.call();
    case 'ask_ai':
      onAskFloor?.call();
    case 'similar':
      onFindSimilar?.call();
    case 'copy_text':
      onCopyPlainText();
    case 'copy_link':
      onCopyPostLink();
    case 'browser':
      onOpenPostInBrowser();
    case 'report_issue':
      onReportFloorIssue?.call();
  }
}

Future<void> _showMobileFloorActionSheet(
  BuildContext context, {
  required Post post,
  VoidCallback? onReplyFloor,
  VoidCallback? onQuoteFloor,
  VoidCallback? onEditFloor,
  required VoidCallback? onAskFloor,
  required VoidCallback? onFindSimilar,
  required VoidCallback onCopyPlainText,
  required VoidCallback onCopyPostLink,
  required VoidCallback onOpenPostInBrowser,
  VoidCallback? onReportFloorIssue,
  bool isBookmarked = false,
  bool hasNote = false,
  VoidCallback? onAddBookmark,
  VoidCallback? onEditNote,
  VoidCallback? onRemoveBookmark,
}) async {
  final tokens = DejavuThemeTokens.of(context);
  final floorLabel = post.floor != null ? '#${post.floor} 楼' : '该楼层';
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => SingleChildScrollView(
      child: EditorialSheetContainer(
        title: '$floorLabel · ${post.authorName}',
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (onReplyFloor != null)
                ListTile(
                  leading: Icon(
                    FLucideIcons.reply,
                    size: 18,
                    color: tokens.accentPrimary,
                  ),
                  title: const Text('回复此楼'),
                  onTap: () {
                    Navigator.pop(ctx);
                    onReplyFloor.call();
                  },
                ),
              if (onQuoteFloor != null)
                ListTile(
                  leading: Icon(
                    FLucideIcons.quote,
                    size: 18,
                    color: tokens.accentPrimary,
                  ),
                  title: const Text('引用此楼'),
                  onTap: () {
                    Navigator.pop(ctx);
                    onQuoteFloor.call();
                  },
                ),
              if (onEditFloor != null)
                ListTile(
                  key: const Key('floor_sheet_edit_post'),
                  leading: Icon(
                    FLucideIcons.penLine,
                    size: 18,
                    color: tokens.accentPrimary,
                  ),
                  title: Text(post.floor == 1 ? '编辑此主题' : '编辑此楼'),
                  onTap: () {
                    Navigator.pop(ctx);
                    onEditFloor.call();
                  },
                ),
              if (isBookmarked) ...<Widget>[
                if (onEditNote != null)
                  ListTile(
                    leading: Icon(
                      FLucideIcons.penLine,
                      size: 18,
                      color: tokens.accentPrimary,
                    ),
                    title: Text(hasNote ? '编辑此楼批注' : '写一句批注'),
                    onTap: () {
                      Navigator.pop(ctx);
                      onEditNote.call();
                    },
                  ),
                if (onRemoveBookmark != null)
                  ListTile(
                    leading: Icon(
                      FLucideIcons.bookmarkMinus,
                      size: 18,
                      color: tokens.semanticDanger,
                    ),
                    title: const Text('取消收楼'),
                    onTap: () {
                      Navigator.pop(ctx);
                      onRemoveBookmark.call();
                    },
                  ),
              ] else if (onAddBookmark != null)
                ListTile(
                  leading: EditorialBookmarkGlyph(
                    saved: false,
                    size: 18,
                    cutoutColor: tokens.bgSurface,
                  ),
                  title: const Text('收楼为本机快照'),
                  onTap: () {
                    Navigator.pop(ctx);
                    onAddBookmark.call();
                  },
                ),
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
                    onAskFloor.call();
                  },
                ),
              if (onFindSimilar != null)
                ListTile(
                  key: const Key('floor_sheet_similar'),
                  leading: const Icon(FLucideIcons.textSearch, size: 18),
                  title: Text(post.floor == 1 ? '找相似的主题' : '找与本楼相似的帖子'),
                  onTap: () {
                    Navigator.pop(ctx);
                    onFindSimilar.call();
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
              if (onReportFloorIssue != null)
                ListTile(
                  key: const Key('floor_sheet_report_issue'),
                  leading: Icon(
                    FLucideIcons.flag,
                    size: 18,
                    color: tokens.inkSecondary,
                  ),
                  title: const Text('反馈本楼问题'),
                  onTap: () {
                    Navigator.pop(ctx);
                    onReportFloorIssue();
                  },
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

String _formatFullPostTimestamp(DateTime utc) {
  final l = utc.toLocal();
  String p2(int n) => n.toString().padLeft(2, '0');
  return '${l.year}-${p2(l.month)}-${p2(l.day)} ${p2(l.hour)}:${p2(l.minute)}';
}

String _formatRelativePostTimestamp(DateTime utc) {
  final now = DateTime.now();
  final l = utc.toLocal();
  final diff = now.difference(l);
  if (diff.inMinutes < 1 && !diff.isNegative) return '刚刚';
  if (diff.inMinutes < 60 && !diff.isNegative) return '${diff.inMinutes} 分钟前';
  if (diff.inHours < 24 && l.day == now.day) {
    return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }
  return _formatFullPostTimestamp(utc);
}

class _FloorBylineHeader extends StatelessWidget {
  const _FloorBylineHeader({
    super.key,
    required this.post,
    required this.isOpHero,
    required this.isOpAuthor,
    required this.backgroundColor,
    required this.avatarProvider,
    this.onTapAuthor,
    this.onTapClientTagUrl,
    this.onReplyFloor,
    this.isBookmarked = false,
    this.hasNote = false,
    this.onToggleBookmark,
    this.isPinnedOverlay = false,
  });

  final Post post;
  final bool isOpHero;
  final bool isOpAuthor;
  final Color backgroundColor;
  final ImageProvider<Object>? avatarProvider;
  final VoidCallback? onTapAuthor;
  final VoidCallback? onTapClientTagUrl;
  final VoidCallback? onReplyFloor;
  final bool isBookmarked;
  final bool hasNote;
  final ValueChanged<Rect?>? onToggleBookmark;
  final bool isPinnedOverlay;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final canTapAuthor =
        onTapAuthor != null && post.authorId.isNotEmpty && post.authorId != '0';
    return AnimatedContainer(
      duration: DejavuMotion.standard(context),
      curve: DejavuMotion.standardCurve,
      color: backgroundColor,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
      child: Row(
        children: <Widget>[
          MouseRegion(
            cursor: canTapAuthor
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            child: GestureDetector(
              key: ValueKey<String>('floor_avatar_${post.id}'),
              behavior: HitTestBehavior.opaque,
              onTap: canTapAuthor ? onTapAuthor : null,
              child: MonogramAvatar(
                name: post.authorName,
                seed: post.authorId,
                size: isOpHero ? 38 : 30,
                imageProvider: avatarProvider,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: MouseRegion(
                        cursor: canTapAuthor
                            ? SystemMouseCursors.click
                            : SystemMouseCursors.basic,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: canTapAuthor ? onTapAuthor : null,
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
                          color: tokens.accentPrimarySoft,
                          border: Border.all(color: tokens.accentPrimaryBorder),
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rXs,
                          ),
                        ),
                        child: Text(
                          '楼主',
                          style: type.metaMono.copyWith(
                            fontSize: 10,
                            color: tokens.accentPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                _FloorMetaSubtitleRow(
                  post: post,
                  onTapClientTagUrl: onTapClientTagUrl,
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          // F1: single restrained reply icon button to the left of #N (≥40dp expanded hit box)
          if (onReplyFloor != null)
            Semantics(
              button: true,
              label: post.floor != null ? '回复 #${post.floor} 楼' : '回复此楼',
              child: Tooltip(
                message: '回复此楼（可在底坞切换引用）',
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: OverflowBox(
                    maxWidth: 40,
                    maxHeight: 40,
                    child: InkResponse(
                      key: ValueKey<String>(
                        '${isPinnedOverlay ? 'pinned_' : ''}floor_reply_${post.id}',
                      ),
                      onTap: onReplyFloor,
                      radius: 20,
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: Center(
                          child: Icon(
                            FLucideIcons.reply,
                            size: 14,
                            color: tokens.inkMuted.withValues(alpha: 0.78),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(width: 4),
          Text(
            post.floor != null ? '#${post.floor}' : '#?',
            style: type.metaMono.copyWith(
              color: isBookmarked ? tokens.accentPrimary : tokens.inkMuted,
              fontWeight: isBookmarked ? FontWeight.w700 : FontWeight.w600,
            ),
          ),
          if (onToggleBookmark != null) ...<Widget>[
            const SizedBox(width: 1),
            Transform.translate(
              offset: const Offset(2, 0),
              child: Builder(
                builder: (btnCtx) => EditorialBookmarkIconButton(
                  key: ValueKey<String>(
                    '${isPinnedOverlay ? 'pinned_' : ''}floor_bookmark_${post.id}',
                  ),
                  saved: isBookmarked,
                  hasNote: hasNote,
                  iconSize: 14.5,
                  visualSize: 20,
                  minTargetSize: 40,
                  cutoutColor: backgroundColor,
                  tooltip: isBookmarked
                      ? (hasNote ? '编辑此楼批注或移除快照' : '添加批注或移除快照')
                      : '收楼为本机永久快照',
                  semanticsLabel: isBookmarked
                      ? (hasNote ? '已收楼且有批注，点按编辑批注或移除' : '已收楼，点按添加批注或移除')
                      : '收楼为本机快照',
                  onPressed: () =>
                      onToggleBookmark!(editorialAnchorRectFromContext(btnCtx)),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Renders `relativeTime · clientTag · 已编辑` under the floor author name,
/// preserving low-key tap-to-peek interactivity when [post.clientTagUrl] is
/// present without adding visual noise.
class _FloorMetaSubtitleRow extends StatefulWidget {
  const _FloorMetaSubtitleRow({required this.post, this.onTapClientTagUrl});

  final Post post;
  final VoidCallback? onTapClientTagUrl;

  @override
  State<_FloorMetaSubtitleRow> createState() => _FloorMetaSubtitleRowState();
}

class _FloorMetaSubtitleRowState extends State<_FloorMetaSubtitleRow> {
  bool _hoveredTag = false;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final baseStyle = type.metaMono.copyWith(fontSize: 11);
    final post = widget.post;
    final hasTag = post.clientTag != null && post.clientTag!.isNotEmpty;
    final hasEdited = post.editNote != null || post.editedAt != null;
    final canTapTag = hasTag && widget.onTapClientTagUrl != null;

    if (!canTapTag) {
      return Tooltip(
        message: _formatFullPostTimestamp(post.postedAt),
        child: Text(
          <String>[
            _formatRelativePostTimestamp(post.postedAt),
            if (hasTag) post.clientTag!,
            if (hasEdited) '已编辑',
          ].join(' · '),
          style: baseStyle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }

    return Row(
      children: <Widget>[
        Flexible(
          flex: 2,
          child: Tooltip(
            message: _formatFullPostTimestamp(post.postedAt),
            child: Text(
              _formatRelativePostTimestamp(post.postedAt),
              style: baseStyle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        Text(' · ', style: baseStyle),
        Flexible(
          flex: 3,
          child: Tooltip(
            message: '点击速览 ${post.clientTag!} 客户端帖',
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              onEnter: (_) => setState(() => _hoveredTag = true),
              onExit: (_) => setState(() => _hoveredTag = false),
              child: GestureDetector(
                key: ValueKey<String>('floor_client_tag_${post.id}'),
                behavior: HitTestBehavior.opaque,
                onTap: widget.onTapClientTagUrl,
                child: Text(
                  post.clientTag!,
                  style: baseStyle.copyWith(
                    color: _hoveredTag ? tokens.accentPrimary : tokens.inkMuted,
                    decoration: TextDecoration.underline,
                    decorationStyle: TextDecorationStyle.dotted,
                    decorationColor: _hoveredTag
                        ? tokens.accentPrimary
                        : tokens.borderStrong,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
        ),
        if (hasEdited)
          Flexible(
            flex: 1,
            child: Text(
              ' · 已编辑',
              style: baseStyle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
    );
  }
}

class _FloorCard extends StatelessWidget {
  const _FloorCard({
    required this.postIndex,
    required this.masthead,
    required this.hasNewRepliesDivider,
    required this.showBottomBorder,
    required this.post,
    required this.threadTitle,
    required this.boardLabel,
    required this.typeLabel,
    required this.replyCount,
    required this.isOpHero,
    required this.isOpAuthor,
    required this.spotlighted,
    required this.spotlightIsAi,
    required this.avatarCache,
    required this.avatarUri,
    required this.contentView,
    required this.onOpenPostInBrowser,
    required this.onCopyPlainText,
    required this.onCopyPostLink,
    this.onReportFloorIssue,
    this.savedNote,
    this.onToggleBookmark,
    this.onEditNote,
    this.onRemoveBookmark,
    this.onReplyFloor,
    this.onQuoteFloor,
    this.onEditFloor,
    this.onAskFloor,
    this.onFindSimilar,
    this.onTapAuthor,
    this.onTapClientTagUrl,
    this.trailing,
    this.dimmedByColorFocus = false,
  });

  final int postIndex;
  final Widget? masthead;
  final bool hasNewRepliesDivider;
  final bool showBottomBorder;
  final Post post;
  final String threadTitle;
  final String boardLabel;
  final String? typeLabel;
  final int replyCount;
  final bool isOpHero;
  final bool isOpAuthor;
  final bool spotlighted;
  final bool spotlightIsAi;
  final AvatarDiskCache avatarCache;
  final Uri? avatarUri;
  final Widget contentView;
  final VoidCallback onOpenPostInBrowser;
  final VoidCallback onCopyPlainText;
  final VoidCallback onCopyPostLink;
  final ValueChanged<Rect?>? onReportFloorIssue;
  final LocalPostNote? savedNote;
  final ValueChanged<Rect?>? onToggleBookmark;
  final VoidCallback? onEditNote;
  final VoidCallback? onRemoveBookmark;
  final VoidCallback? onReplyFloor;
  final VoidCallback? onQuoteFloor;
  final VoidCallback? onEditFloor;
  final VoidCallback? onAskFloor;
  final VoidCallback? onFindSimilar;
  final VoidCallback? onTapAuthor;
  final VoidCallback? onTapClientTagUrl;
  final Widget? trailing;
  final bool dimmedByColorFocus;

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
        ? (spotlightIsAi ? tokens.accentAiSoft : tokens.accentPrimarySoft)
        : Colors.transparent;
    final headerBg = spotlighted
        ? Color.alphaBlend(spotlightBg, tokens.bgCanvas)
        : tokens.bgCanvas;
    final spotlightDuration = DejavuMotion.standard(context);

    late final estMinutes =
        ((post.content.plainText().length + replyCount * 45) / 420)
            .ceil()
            .clamp(1, 60);

    Widget highlightBody(Widget body) => hasNewRepliesDivider
        ? AnimatedContainer(
            duration: spotlightDuration,
            curve: DejavuMotion.standardCurve,
            color: spotlightBg,
            child: body,
          )
        : body;

    void openMobileFloorMenu() {
      unawaited(
        _showMobileFloorActionSheet(
          context,
          post: post,
          onReplyFloor: onReplyFloor,
          onQuoteFloor: onQuoteFloor,
          onEditFloor: onEditFloor,
          onAskFloor: onAskFloor,
          onFindSimilar: onFindSimilar,
          isBookmarked: savedNote?.explicitBookmark ?? false,
          hasNote: savedNote?.hasNote ?? false,
          onAddBookmark: onToggleBookmark != null
              ? () => onToggleBookmark!(null)
              : null,
          onEditNote: onEditNote,
          onRemoveBookmark: onRemoveBookmark,
          onCopyPlainText: onCopyPlainText,
          onCopyPostLink: onCopyPostLink,
          onOpenPostInBrowser: onOpenPostInBrowser,
          onReportFloorIssue: onReportFloorIssue == null
              ? null
              : () => onReportFloorIssue!(null),
        ),
      );
    }

    final floorCard = AnimatedContainer(
      // Keep the new-replies masthead on the reading canvas during floor jumps.
      duration: hasNewRepliesDivider ? Duration.zero : spotlightDuration,
      curve: DejavuMotion.standardCurve,
      color: hasNewRepliesDivider ? Colors.transparent : spotlightBg,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: DejavuThemeTokens.maxReadingWidth,
          ),
          child: GestureDetector(
            // Note: on desktop, right-clicking inside post prose when there is
            // an active text selection is owned by SelectionArea's context menu
            // (HighlightSelectionFloatingBar); non-body chrome (masthead, header,
            // deleted stamp, edit footer, floor note strip) opens the floor menu.
            // On mobile, long-press is likewise attached only to non-body chrome
            // so long-pressing post prose triggers SelectionArea highlighting.
            child: _StickyFloorItem(
              postIndex: postIndex,
              masthead: isOpHero
                  ? GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onSecondaryTapUp: isDesktop
                          ? (details) => unawaited(
                              _showFloorContextMenu(
                                context,
                                details.globalPosition,
                                onReplyFloor: onReplyFloor,
                                onQuoteFloor: onQuoteFloor,
                                onEditFloor: onEditFloor,
                                isFirstPost: post.floor == 1,
                                onAskFloor: onAskFloor,
                                onFindSimilar: onFindSimilar,
                                isBookmarked:
                                    savedNote?.explicitBookmark ?? false,
                                hasNote: savedNote?.hasNote ?? false,
                                onAddBookmark: onToggleBookmark != null
                                    ? () => onToggleBookmark!(null)
                                    : null,
                                onEditNote: onEditNote,
                                onRemoveBookmark: onRemoveBookmark,
                                onCopyPlainText: onCopyPlainText,
                                onCopyPostLink: onCopyPostLink,
                                onOpenPostInBrowser: onOpenPostInBrowser,
                                onReportFloorIssue: onReportFloorIssue == null
                                    ? null
                                    : () => onReportFloorIssue!(
                                        Rect.fromLTWH(
                                          details.globalPosition.dx,
                                          details.globalPosition.dy,
                                          1,
                                          1,
                                        ),
                                      ),
                              ),
                            )
                          : null,
                      onLongPress: !isDesktop ? openMobileFloorMenu : null,
                      child: SelectionContainer.disabled(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(20, 26, 20, 4),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  // Magazine Editorial Hero Masthead for OP (1#)
                                  Wrap(
                                    spacing: 8,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: <Widget>[
                                      Text(
                                        boardLabel.toUpperCase(),
                                        style: type.microCaps.copyWith(
                                          color: tokens.accentPrimary,
                                        ),
                                      ),
                                      if (typeLabel != null)
                                        Text(
                                          '· $typeLabel',
                                          style: type.microCaps,
                                        ),
                                      Text(
                                        '· 约 $estMinutes 分钟阅读 · ${replyCount + 1} 楼',
                                        style: type.metaMono,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    threadTitle,
                                    style: type.threadHeroTitle,
                                  ),
                                ],
                              ),
                            ),
                            ?masthead,
                          ],
                        ),
                      ),
                    )
                  : masthead,
              header: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onSecondaryTapUp: isDesktop
                    ? (details) => unawaited(
                        _showFloorContextMenu(
                          context,
                          details.globalPosition,
                          onReplyFloor: onReplyFloor,
                          onQuoteFloor: onQuoteFloor,
                          onEditFloor: onEditFloor,
                          isFirstPost: post.floor == 1,
                          onAskFloor: onAskFloor,
                          onFindSimilar: onFindSimilar,
                          isBookmarked: savedNote?.explicitBookmark ?? false,
                          hasNote: savedNote?.hasNote ?? false,
                          onAddBookmark: onToggleBookmark != null
                              ? () => onToggleBookmark!(null)
                              : null,
                          onEditNote: onEditNote,
                          onRemoveBookmark: onRemoveBookmark,
                          onCopyPlainText: onCopyPlainText,
                          onCopyPostLink: onCopyPostLink,
                          onOpenPostInBrowser: onOpenPostInBrowser,
                          onReportFloorIssue: onReportFloorIssue == null
                              ? null
                              : () => onReportFloorIssue!(
                                  Rect.fromLTWH(
                                    details.globalPosition.dx,
                                    details.globalPosition.dy,
                                    1,
                                    1,
                                  ),
                                ),
                        ),
                      )
                    : null,
                onLongPress: !isDesktop ? openMobileFloorMenu : null,
                child: SelectionContainer.disabled(
                  child: _FloorBylineHeader(
                    key: ValueKey<String>('floor_header_${post.id}'),
                    post: post,
                    isOpHero: isOpHero,
                    isOpAuthor: isOpAuthor,
                    backgroundColor: headerBg,
                    avatarProvider: avatarProvider,
                    onTapAuthor: onTapAuthor,
                    onTapClientTagUrl: onTapClientTagUrl,
                    onReplyFloor: onReplyFloor,
                    isBookmarked: savedNote?.explicitBookmark ?? false,
                    hasNote: savedNote?.hasNote ?? false,
                    onToggleBookmark: onToggleBookmark,
                  ),
                ),
              ),
              body: highlightBody(
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    DecoratedBox(
                      decoration: BoxDecoration(
                        border: showBottomBorder
                            ? Border(
                                bottom: BorderSide(color: tokens.borderSubtle),
                              )
                            : null,
                      ),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          20,
                          isOpHero ? 8 : 4,
                          20,
                          type.floorBottomPadding,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            // Floor Content or Deleted Archival Stamp
                            if (post.isDeleted)
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onLongPress: !isDesktop
                                    ? openMobileFloorMenu
                                    : null,
                                child: SelectionContainer.disabled(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 12,
                                    ),
                                    decoration: BoxDecoration(
                                      color: tokens.bgSubtle,
                                      borderRadius: BorderRadius.circular(
                                        DejavuThemeTokens.rSm,
                                      ),
                                      border: Border.all(
                                        color: tokens.borderSubtle,
                                      ),
                                    ),
                                    child: Text(
                                      '该楼层已由作者删除或被版主隐藏。',
                                      style: type.quoteBody.copyWith(
                                        color: tokens.inkMuted,
                                        fontStyle: FontStyle.italic,
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            else ...<Widget>[
                              contentView,
                              if (post.editNote != null &&
                                  post.editNote!.isNotEmpty) ...<Widget>[
                                const SizedBox(height: 10),
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onLongPress: !isDesktop
                                      ? openMobileFloorMenu
                                      : null,
                                  child: SelectionContainer.disabled(
                                    child: Text(
                                      post.editNote!,
                                      style: type.metaMono.copyWith(
                                        fontSize: 10.5,
                                        color: tokens.inkMuted,
                                        fontStyle: FontStyle.italic,
                                      ),
                                    ),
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
                                        color: tokens.accentPrimary,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                              // Quiet warm-paper vermilion annotation strip above bottom divider
                              // (zero height when snapshot has no annotation text).
                              if (savedNote != null &&
                                  savedNote!.hasNote) ...<Widget>[
                                const SizedBox(height: 12),
                                SelectionContainer.disabled(
                                  child: InkWell(
                                    key: ValueKey<String>(
                                      'floor_note_strip_${post.id}',
                                    ),
                                    onTap: onEditNote,
                                    onLongPress: !isDesktop
                                        ? openMobileFloorMenu
                                        : null,
                                    borderRadius: BorderRadius.circular(
                                      DejavuThemeTokens.rSm,
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.fromLTRB(
                                        10,
                                        8,
                                        10,
                                        8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: tokens.bgSubtle,
                                        borderRadius: BorderRadius.circular(
                                          DejavuThemeTokens.rSm,
                                        ),
                                        border: Border(
                                          left: BorderSide(
                                            color: tokens.accentPrimary,
                                            width: 2,
                                          ),
                                        ),
                                      ),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: <Widget>[
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              top: 2,
                                            ),
                                            child: Icon(
                                              FLucideIcons.penLine,
                                              size: 13,
                                              color: tokens.accentPrimary,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              savedNote!.noteText,
                                              style: type.uiLabel.copyWith(
                                                fontSize: 13,
                                                height: 1.48,
                                                fontWeight: FontWeight.w400,
                                                color: tokens.inkPrimary,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            '编辑',
                                            style: type.metaMono.copyWith(
                                              fontSize: 11,
                                              color: tokens.inkMuted,
                                            ),
                                          ),
                                        ],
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
                    if (trailing != null)
                      SelectionContainer.disabled(
                        child: ColoredBox(
                          color: tokens.bgCanvas,
                          child: trailing,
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
    if (!dimmedByColorFocus) return floorCard;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return AnimatedOpacity(
      key: ValueKey<String>('floor_dimmed_${post.id}'),
      duration: reduceMotion ? Duration.zero : DejavuMotion.micro(context),
      opacity: 0.26,
      child: floorCard,
    );
  }
}

enum _FloorItemSlot { masthead, header, body }

/// Vertically stacks a floor's optional masthead, inline header, and body while
/// exposing exact post-layout header metrics to [_SliverStickyFloorOverlay].
class _StickyFloorItem
    extends SlottedMultiChildRenderObjectWidget<_FloorItemSlot, RenderBox> {
  const _StickyFloorItem({
    required this.postIndex,
    this.masthead,
    required this.header,
    required this.body,
  });

  final int postIndex;
  final Widget? masthead;
  final Widget header;
  final Widget body;

  @override
  Iterable<_FloorItemSlot> get slots => _FloorItemSlot.values;

  @override
  Widget? childForSlot(_FloorItemSlot slot) => switch (slot) {
    _FloorItemSlot.masthead => masthead,
    _FloorItemSlot.header => header,
    _FloorItemSlot.body => body,
  };

  @override
  _RenderStickyFloorItem createRenderObject(BuildContext context) =>
      _RenderStickyFloorItem(postIndex: postIndex);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderStickyFloorItem renderObject,
  ) {
    renderObject.postIndex = postIndex;
  }
}

class _RenderStickyFloorItem extends RenderBox
    with SlottedContainerRenderObjectMixin<_FloorItemSlot, RenderBox> {
  _RenderStickyFloorItem({required this.postIndex});

  int postIndex;
  double _headerTopOffset = 0.0;
  double _totalHeight = 0.0;

  RenderBox? get _masthead => childForSlot(_FloorItemSlot.masthead);
  RenderBox? get _header => childForSlot(_FloorItemSlot.header);
  RenderBox? get _body => childForSlot(_FloorItemSlot.body);

  double get headerTopOffset => _headerTopOffset;
  double get totalHeight => _totalHeight;

  BoxConstraints _childConstraints(BoxConstraints constraints) {
    return constraints.hasBoundedWidth
        ? BoxConstraints(
            minWidth: constraints.maxWidth,
            maxWidth: constraints.maxWidth,
          )
        : constraints.loosen();
  }

  @override
  double computeMinIntrinsicWidth(double height) {
    var w = 0.0;
    for (final child in children) {
      w = math.max(w, child.getMinIntrinsicWidth(double.infinity));
    }
    return w;
  }

  @override
  double computeMaxIntrinsicWidth(double height) {
    var w = 0.0;
    for (final child in children) {
      w = math.max(w, child.getMaxIntrinsicWidth(double.infinity));
    }
    return w;
  }

  @override
  double computeMinIntrinsicHeight(double width) {
    var h = 0.0;
    for (final child in children) {
      h += child.getMinIntrinsicHeight(width);
    }
    return h;
  }

  @override
  double computeMaxIntrinsicHeight(double width) {
    var h = 0.0;
    for (final child in children) {
      h += child.getMaxIntrinsicHeight(width);
    }
    return h;
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final inner = _childConstraints(constraints);
    var width = 0.0;
    var height = 0.0;
    for (final child in children) {
      final childSize = child.getDryLayout(inner);
      width = math.max(width, childSize.width);
      height += childSize.height;
    }
    return constraints.constrain(Size(width, height));
  }

  @override
  void performLayout() {
    final inner = _childConstraints(constraints);
    var width = 0.0;
    var y = 0.0;
    final masthead = _masthead;
    if (masthead != null) {
      masthead.layout(inner, parentUsesSize: true);
      (masthead.parentData! as BoxParentData).offset = Offset.zero;
      width = math.max(width, masthead.size.width);
      y += masthead.size.height;
    }
    _headerTopOffset = y;
    for (final child in <RenderBox?>[_header, _body]) {
      if (child == null) continue;
      child.layout(inner, parentUsesSize: true);
      (child.parentData! as BoxParentData).offset = Offset(0, y);
      width = math.max(width, child.size.width);
      y += child.size.height;
    }
    _totalHeight = y;
    size = constraints.constrain(Size(width, y));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in <RenderBox?>[_masthead, _header, _body]) {
      if (child == null) continue;
      final childParentData = child.parentData! as BoxParentData;
      context.paintChild(child, offset + childParentData.offset);
    }
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final childParentData = child.parentData! as BoxParentData;
    final offset = childParentData.offset;
    if (offset != Offset.zero) {
      transform.translateByDouble(offset.dx, offset.dy, 0.0, 1.0);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final child in <RenderBox?>[_body, _header, _masthead]) {
      if (child == null) continue;
      final childParentData = child.parentData! as BoxParentData;
      final hit = result.addWithPaintOffset(
        offset: childParentData.offset,
        position: position,
        hitTest: (BoxHitTestResult result, Offset transformed) =>
            child.hitTest(result, position: transformed),
      );
      if (hit) return true;
    }
    return false;
  }
}

class _StickyHeaderConstraints extends BoxConstraints {
  const _StickyHeaderConstraints({
    required this.activePostIndex,
    required super.minWidth,
    required super.maxWidth,
  });

  final int? activePostIndex;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is _StickyHeaderConstraints &&
        other.activePostIndex == activePostIndex &&
        super == other;
  }

  @override
  int get hashCode => Object.hash(super.hashCode, activePostIndex);
}

class _PinnedFloorHeaderHost extends AbstractLayoutBuilder<int?> {
  const _PinnedFloorHeaderHost({required this.builder, required this.version});

  @override
  final Widget Function(BuildContext context, int? postIndex) builder;

  final Object version;

  @override
  bool updateShouldRebuild(covariant _PinnedFloorHeaderHost oldWidget) =>
      oldWidget.version != version;

  @override
  _RenderPinnedFloorHeaderHost createRenderObject(BuildContext context) =>
      _RenderPinnedFloorHeaderHost();
}

class _RenderPinnedFloorHeaderHost extends RenderBox
    with
        RenderObjectWithChildMixin<RenderBox>,
        RenderObjectWithLayoutCallbackMixin,
        RenderAbstractLayoutBuilderMixin<int?, RenderBox> {
  @override
  int? get layoutInfo =>
      (constraints as _StickyHeaderConstraints).activePostIndex;

  @override
  void performLayout() {
    runLayoutCallback();
    final child = this.child;
    if (child != null) {
      child.layout(
        BoxConstraints(
          minWidth: constraints.minWidth,
          maxWidth: constraints.maxWidth,
        ),
        parentUsesSize: true,
      );
      size = constraints.constrain(child.size);
    } else {
      size = constraints.smallest;
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child != null) {
      context.paintChild(child, offset);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    return child?.hitTest(result, position: position) ?? false;
  }
}

enum _StickyOverlaySlot { sliver, header }

/// Sliver-native sticky floor header overlay wrapping [SuperSliverList].
///
/// Computes the active pinned floor and exact push-out offset synchronously
/// inside [RenderViewport.performLayout] (including across
/// `scrollOffsetCorrection` / `correctBy` passes) and paints the pinned header
/// directly in viewport coordinates at `y = 0.0` with zero item repaints,
/// zero dual-layer offset cancellation, and zero 1-frame lag.
class _SliverStickyFloorOverlay
    extends
        SlottedMultiChildRenderObjectWidget<_StickyOverlaySlot, RenderObject> {
  const _SliverStickyFloorOverlay({
    required this.sliver,
    required this.header,
    required this.pinnedDividerColor,
    required this.readingMetrics,
  });

  final Widget sliver;
  final Widget header;
  final Color pinnedDividerColor;
  final (double, double) readingMetrics;

  @override
  Iterable<_StickyOverlaySlot> get slots => _StickyOverlaySlot.values;

  @override
  Widget? childForSlot(_StickyOverlaySlot slot) => switch (slot) {
    _StickyOverlaySlot.sliver => sliver,
    _StickyOverlaySlot.header => header,
  };

  @override
  _RenderSliverStickyFloorOverlay createRenderObject(BuildContext context) =>
      _RenderSliverStickyFloorOverlay(pinnedDividerColor, readingMetrics);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSliverStickyFloorOverlay renderObject,
  ) {
    renderObject.pinnedDividerColor = pinnedDividerColor;
    renderObject.readingMetrics = readingMetrics;
  }
}

class _RenderSliverStickyFloorOverlay extends RenderSliver
    with
        SlottedContainerRenderObjectMixin<_StickyOverlaySlot, RenderObject>,
        RenderSliverHelpers
    implements ImageReflowAnchorHost {
  _RenderSliverStickyFloorOverlay(
    this._pinnedDividerColor,
    this._readingMetrics,
  );

  Color _pinnedDividerColor;
  set pinnedDividerColor(Color value) {
    if (_pinnedDividerColor == value) return;
    _pinnedDividerColor = value;
    markNeedsPaint();
  }

  (double, double) _readingMetrics;
  ({RenderBox floor, double top})? _visibleFloor, _reflowAnchor;

  ({RenderBox marker, double top, double scrollOffset})? _imageAnchor;

  @override
  void preserveImageAnchor(RenderBox marker) {
    final top = marker.localToGlobal(Offset.zero, ancestor: this).dy;
    // The lowest changed block covers any other reflows above it this frame.
    if (_imageAnchor == null || top > _imageAnchor!.top) {
      _imageAnchor = (
        marker: marker,
        top: top,
        scrollOffset: constraints.scrollOffset,
      );
    }
    markNeedsLayout();
  }

  set readingMetrics((double, double) metrics) {
    if (metrics == _readingMetrics) return;
    _readingMetrics = metrics;
    _reflowAnchor = _visibleFloor;
    markNeedsLayout();
  }

  int? _activePostIndex;
  double _pinnedY = 0;
  double _pinnedDividerAlpha = 0;

  RenderSliver? get _sliver =>
      childForSlot(_StickyOverlaySlot.sliver) as RenderSliver?;
  RenderBox? get _header =>
      childForSlot(_StickyOverlaySlot.header) as RenderBox?;

  RenderSliverMultiBoxAdaptor? _findSliverAdaptor(RenderSliver? sliver) {
    RenderObject? node = sliver;
    while (node != null) {
      if (node is RenderSliverMultiBoxAdaptor) return node;
      if (node is RenderObjectWithChildMixin<RenderSliver>) {
        node = node.child;
      } else {
        return null;
      }
    }
    return null;
  }

  ({double extraTopOffset, _RenderStickyFloorItem item})? _findFloorItem(
    RenderBox sliverChild,
  ) {
    RenderObject? node = sliverChild;
    var extraTop = 0.0;
    while (node != null) {
      if (node is _RenderStickyFloorItem) {
        return (extraTopOffset: extraTop, item: node);
      }
      if (node is RenderObjectWithChildMixin<RenderBox>) {
        node = node.child;
      } else if (node is RenderFlex) {
        final last = node.lastChild;
        if (last == null) return null;
        extraTop += (last.parentData! as BoxParentData).offset.dy;
        node = last;
      } else {
        return null;
      }
    }
    return null;
  }

  @override
  double? childScrollOffset(RenderObject child) => 0.0;

  @override
  double childMainAxisPosition(RenderObject child) {
    if (child == _header) return _pinnedY;
    return 0.0;
  }

  @override
  void performLayout() {
    final sliver = _sliver;
    if (sliver == null) {
      geometry = SliverGeometry.zero;
      return;
    }

    sliver.layout(constraints, parentUsesSize: true);
    final sliverGeometry = sliver.geometry!;
    if (sliverGeometry.scrollOffsetCorrection != null) {
      geometry = sliverGeometry;
      return;
    }

    final imageAnchor = _imageAnchor;
    _imageAnchor = null;
    if (imageAnchor != null && imageAnchor.marker.attached) {
      final top = imageAnchor.marker
          .localToGlobal(Offset.zero, ancestor: this)
          .dy;
      final correction =
          top -
          imageAnchor.top +
          constraints.scrollOffset -
          imageAnchor.scrollOffset;
      if (correction.isFinite && correction.abs() > precisionErrorTolerance) {
        _reflowAnchor = null;
        geometry = SliverGeometry(scrollOffsetCorrection: correction);
        return;
      }
    }

    int? activeIndex;
    var activeBottom = 0.0;
    var activeHeaderTop = 0.0;

    final adaptor = _findSliverAdaptor(sliver);
    // Preserve the first visible floor and its intra-floor offset throughout
    // the theme animation, before painting the reflowed list or pinned byline.
    final anchor = _reflowAnchor;
    _reflowAnchor = null;
    if (anchor != null && adaptor != null && anchor.floor.parent == adaptor) {
      final info = _findFloorItem(anchor.floor);
      final targetTop = info == null
          ? anchor.top
          : math.max(
              anchor.top,
              1 - info.extraTopOffset - info.item.totalHeight,
            );
      final correction =
          adaptor.childMainAxisPosition(anchor.floor) - targetTop;
      // The next animation frame uses this layout as its anchor. Correct
      // subpixel shifts here as well, or they accumulate across rhythm stops.
      if (correction.abs() > precisionErrorTolerance) {
        geometry = SliverGeometry(scrollOffsetCorrection: correction);
        return;
      }
    }
    _visibleFloor = null;
    if (adaptor != null && constraints.scrollOffset > 0) {
      var item = adaptor.firstChild;
      while (item != null) {
        final itemTop = adaptor.childMainAxisPosition(item);
        if (itemTop > 0) break;
        final floorInfo = _findFloorItem(item);
        if (floorInfo != null) {
          final itemBottom =
              itemTop + floorInfo.extraTopOffset + floorInfo.item.totalHeight;
          if (itemBottom > 0) {
            _visibleFloor = (floor: item, top: itemTop);
            final headerTop =
                itemTop +
                floorInfo.extraTopOffset +
                floorInfo.item.headerTopOffset;
            if (headerTop <= 0) {
              activeIndex = floorInfo.item.postIndex;
              activeBottom = itemBottom;
              activeHeaderTop = headerTop;
              break;
            }
          }
        }
        item = adaptor.childAfter(item);
      }
    }

    final header = _header;
    if (header != null) {
      header.layout(
        _StickyHeaderConstraints(
          activePostIndex: activeIndex,
          minWidth: constraints.crossAxisExtent,
          maxWidth: constraints.crossAxisExtent,
        ),
        parentUsesSize: true,
      );
    }

    _activePostIndex = activeIndex;
    if (activeIndex != null && header != null && header.size.height > 0) {
      _pinnedY = math.min(0.0, activeBottom - header.size.height);
      _pinnedDividerAlpha = ((-activeHeaderTop) / 8.0).clamp(0.0, 1.0);
    } else {
      _pinnedY = 0.0;
      _pinnedDividerAlpha = 0.0;
    }

    geometry = _pinnedY < 0 && !sliverGeometry.hasVisualOverflow
        ? SliverGeometry(
            scrollExtent: sliverGeometry.scrollExtent,
            paintExtent: sliverGeometry.paintExtent,
            paintOrigin: sliverGeometry.paintOrigin,
            layoutExtent: sliverGeometry.layoutExtent,
            maxPaintExtent: sliverGeometry.maxPaintExtent,
            maxScrollObstructionExtent:
                sliverGeometry.maxScrollObstructionExtent,
            hitTestExtent: sliverGeometry.hitTestExtent,
            visible: sliverGeometry.visible,
            hasVisualOverflow: true,
            cacheExtent: sliverGeometry.cacheExtent,
          )
        : sliverGeometry;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final sliver = _sliver;
    if (sliver != null && sliver.geometry!.visible) {
      context.paintChild(sliver, offset);
    }

    final header = _header;
    if (_activePostIndex != null && header != null && header.size.height > 0) {
      final headerOffset = offset + Offset(0, _pinnedY);
      context.paintChild(header, headerOffset);

      if (_pinnedDividerAlpha > 0.01) {
        final readingWidth = math.min(
          constraints.crossAxisExtent,
          DejavuThemeTokens.maxReadingWidth,
        );
        final left =
            offset.dx + (constraints.crossAxisExtent - readingWidth) / 2;
        final y = headerOffset.dy + header.size.height - 0.5;
        final paint = Paint()
          ..color = _pinnedDividerColor.withValues(
            alpha: _pinnedDividerColor.a * _pinnedDividerAlpha,
          )
          ..strokeWidth = 1.0;
        context.canvas.drawLine(
          Offset(left, y),
          Offset(left + readingWidth, y),
          paint,
        );
      }
    }
  }

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    if (child == _header && _pinnedY != 0) {
      transform.translateByDouble(0.0, _pinnedY, 0.0, 1.0);
    }
  }

  @override
  bool hitTestChildren(
    SliverHitTestResult result, {
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) {
    final header = _header;
    if (_activePostIndex != null && header != null && header.size.height > 0) {
      final hitHeader = hitTestBoxChild(
        BoxHitTestResult.wrap(result),
        header,
        mainAxisPosition: mainAxisPosition,
        crossAxisPosition: crossAxisPosition,
      );
      if (hitHeader) return true;
    }
    final sliver = _sliver;
    if (sliver != null && sliver.geometry!.hitTestExtent > 0) {
      return sliver.hitTest(
        result,
        mainAxisPosition: mainAxisPosition,
        crossAxisPosition: crossAxisPosition,
      );
    }
    return false;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    final header = _header;
    if (_activePostIndex != null && header != null && header.size.height > 0) {
      visitor(header);
    }
    final sliver = _sliver;
    if (sliver != null &&
        (sliver.geometry!.visible ||
            sliver.geometry!.cacheExtent > 0 ||
            sliver.ensureSemantics)) {
      visitor(sliver);
    }
  }
}

/// Progressive-disclosure inline AI brief card embedded right below the OP Hero.
/// - When this thread is actively generating in background: morphs in-place
///   into a live "编研中" progress card with step title, detail, stopwatch,
///   bottom 2px [EditorialAiHairline], `[展开实时轨迹]`, and `[■ 停止]`.
/// - When cached summary exists: displays a 2-sentence lead excerpt + quick jump to full notes or Q&A.
/// - When no summary yet on a long thread: renders a whisper-quiet dismissible 1-line strip.
class _InlineAiBriefCard extends ConsumerStatefulWidget {
  const _InlineAiBriefCard({
    required this.cachedSummary,
    required this.replyCount,
    required this.onOpenSummary,
    required this.onOpenQa,
    required this.onDismissNudge,
    this.runningTask,
    this.unreadCompletedTask,
    this.onStopRunningTask,
  });

  final StoredSummary? cachedSummary;
  final AiManagedTask? runningTask;
  final AiManagedTask? unreadCompletedTask;
  final int replyCount;
  final VoidCallback onOpenSummary;
  final VoidCallback onOpenQa;
  final VoidCallback? onStopRunningTask;
  final VoidCallback onDismissNudge;

  @override
  ConsumerState<_InlineAiBriefCard> createState() => _InlineAiBriefCardState();
}

class _InlineAiBriefCardState extends ConsumerState<_InlineAiBriefCard> {
  Timer? _ticker;

  void _syncTicker(bool active) {
    final reduce = mounted && MediaQuery.disableAnimationsOf(context);
    if (active && !reduce) {
      _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final runningTask = widget.runningTask;
    _syncTicker(runningTask != null);

    if (runningTask != null) {
      final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      final elapsedSec = (runningTask.liveElapsedMs(nowMs) / 1000)
          .toStringAsFixed(1);
      final ratio = runningTask.stepRatioLabel;
      final detail = runningTask.currentStepDetail;
      final hairlinePhase = liveAiPhase(runningTask.ledger);
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: DejavuThemeTokens.maxReadingWidth,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              child: Container(
                key: const Key('reader_inline_ai_running'),
                decoration: BoxDecoration(
                  color: tokens.accentAi.withValues(
                    alpha: tokens.isDark ? 0.10 : 0.045,
                  ),
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  border: Border.all(color: tokens.accentAiBorder),
                ),
                child: Stack(
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(15, 13, 15, 15),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              const AiStatusBreathingDot(
                                running: true,
                                size: 6,
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                child: Text(
                                  runningTask.kind == AiTaskKind.threadQa
                                      ? 'AI 追问编研中'
                                      : 'AI 脉络编研中',
                                  style: type.microCaps.copyWith(
                                    fontSize: 10.5,
                                    color: tokens.accentAi,
                                  ),
                                ),
                              ),
                              Text(
                                '${ratio.isNotEmpty ? '$ratio · ' : ''}${elapsedSec}s',
                                style: type.metaMono.copyWith(
                                  fontSize: 11,
                                  color: tokens.accentAi,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            runningTask.currentStepHeadline,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: type.uiLabel.copyWith(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: tokens.inkPrimary,
                            ),
                          ),
                          if (detail.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 3),
                            Text(
                              detail,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: type.metaMono.copyWith(
                                fontSize: 11,
                                color: tokens.inkSecondary,
                              ),
                            ),
                          ],
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: <Widget>[
                              EditorialButton(
                                key: const Key('reader_inline_ai_expand_btn'),
                                label: '展开实时轨迹',
                                icon: FLucideIcons.sparkles,
                                compact: true,
                                variant: EditorialButtonVariant.ai,
                                onPressed:
                                    runningTask.kind == AiTaskKind.threadQa
                                    ? widget.onOpenQa
                                    : widget.onOpenSummary,
                              ),
                              if (widget.onStopRunningTask != null)
                                EditorialButton(
                                  key: const Key('reader_inline_ai_stop_btn'),
                                  label: '停止',
                                  icon: FLucideIcons.square,
                                  compact: true,
                                  variant: EditorialButtonVariant.subtle,
                                  onPressed: widget.onStopRunningTask,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: 2,
                      child: EditorialAiHairline(phase: hairlinePhase),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    final cachedSummary = widget.cachedSummary;
    final replyCount = widget.replyCount;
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
                  borderColor: widget.unreadCompletedTask != null
                      ? tokens.semanticPositiveBorder
                      : tokens.accentAi.withValues(alpha: 0.28),
                  padding: const EdgeInsets.fromLTRB(15, 13, 15, 13),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Icon(
                            FLucideIcons.sparkles,
                            size: 13.5,
                            color: widget.unreadCompletedTask != null
                                ? tokens.semanticPositive
                                : tokens.accentAi,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'AI 脉络速览 · ${ref.watch(boardIntelligenceProvider).prompts().labelFor(cachedSummary.mode)} · 覆盖 ${cachedSummary.coveredPostCount} 楼',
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
                          cachedSummary.summaryMd,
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
                            onPressed: widget.onOpenSummary,
                          ),
                          EditorialButton(
                            label: '追问本帖',
                            icon: FLucideIcons.messageSquare,
                            compact: true,
                            variant: EditorialButtonVariant.subtle,
                            onPressed: widget.onOpenQa,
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
                    onTap: widget.onOpenSummary,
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
                            onTap: widget.onDismissNudge,
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: Icon(
                                FLucideIcons.x,
                                size: 13,
                                color: tokens.inkMuted,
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

class _ReaderBookmarkToastPill extends StatelessWidget {
  const _ReaderBookmarkToastPill({
    super.key,
    required this.message,
    this.primaryLabel,
    this.onPrimary,
    this.secondaryLabel,
    this.onSecondary,
  });

  final String message;
  final String? primaryLabel;
  final VoidCallback? onPrimary;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final bg = tokens.isDark ? tokens.bgActive : tokens.inkPrimary;
    final fg = tokens.isDark ? tokens.inkPrimary : tokens.bgSurface;

    return Container(
      constraints: const BoxConstraints(maxWidth: 480),
      padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
        border: Border.all(
          color: tokens.isDark ? tokens.borderStrong : Colors.transparent,
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: tokens.floatingShadowColor,
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Flexible(
            child: Text(
              message,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type.uiLabel.copyWith(fontSize: 12.5, color: fg),
            ),
          ),
          if (primaryLabel != null && onPrimary != null) ...<Widget>[
            const SizedBox(width: 10),
            GestureDetector(
              key: const Key('reader_bookmark_toast_primary'),
              onTap: onPrimary,
              child: Text(
                primaryLabel!,
                style: type.uiLabel.copyWith(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: tokens.accentPrimary,
                ),
              ),
            ),
          ],
          if (secondaryLabel != null && onSecondary != null) ...<Widget>[
            const SizedBox(width: 10),
            GestureDetector(
              key: const Key('reader_bookmark_toast_secondary'),
              onTap: onSecondary,
              child: Text(
                secondaryLabel!,
                style: type.uiLabel.copyWith(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: fg.withValues(alpha: 0.78),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Give the single outer AnimatedSize its target immediately, while keeping
/// the outgoing content painted inside its clip until the fade finishes.
class _MastheadFade extends StatelessWidget {
  const _MastheadFade({required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return visible ? child : const SizedBox.shrink();
    }
    return TweenAnimationBuilder<double>(
      duration: DejavuMotion.standard(context),
      curve: DejavuMotion.standardCurve,
      tween: Tween(end: visible ? 1.0 : 0.0),
      child: child,
      builder: (_, opacity, child) {
        if (!visible && opacity == 0) return const SizedBox.shrink();
        return Align(
          alignment: Alignment.topCenter,
          heightFactor: visible ? 1 : 0,
          child: Opacity(opacity: opacity, child: child),
        );
      },
    );
  }
}

class _ReaderViewFilterChip extends StatelessWidget {
  const _ReaderViewFilterChip({
    required this.buttonKey,
    required this.mode,
    required this.compact,
    required this.tight,
    required this.savedCount,
    required this.videoCount,
    required this.authorName,
    required this.onOpenMenu,
    required this.onClear,
  });

  final GlobalKey buttonKey;
  final _ReaderViewFilterMode mode;
  final bool compact;
  final bool tight;
  final int savedCount;
  final int videoCount;
  final String? authorName;
  final VoidCallback onOpenMenu;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final active = mode != _ReaderViewFilterMode.all;

    final String label = switch (mode) {
      _ReaderViewFilterMode.all => compact ? '全部' : '全部楼层',
      _ReaderViewFilterMode.op => compact ? '楼主' : '只看楼主',
      _ReaderViewFilterMode.author => '只看 ${authorName ?? 'TA'}',
      _ReaderViewFilterMode.saved => '收楼 $savedCount',
      _ReaderViewFilterMode.video => '视频 $videoCount',
    };

    final IconData leadingIcon = switch (mode) {
      _ReaderViewFilterMode.saved => FLucideIcons.bookmark,
      _ReaderViewFilterMode.video => FLucideIcons.play,
      _ => FLucideIcons.listFilter,
    };

    void open() {
      unawaited(HapticFeedback.selectionClick());
      onOpenMenu();
    }

    if (tight && !active) {
      return Tooltip(
        key: buttonKey,
        message: '筛选楼层',
        child: InkWell(
          key: const Key('reader_view_filter_button'),
          onTap: open,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          child: SizedBox.square(
            dimension: 32,
            child: Icon(leadingIcon, size: 16, color: tokens.inkSecondary),
          ),
        ),
      );
    }

    final shortLabel = switch (mode) {
      _ReaderViewFilterMode.author => 'TA',
      _ReaderViewFilterMode.saved => '收楼',
      _ReaderViewFilterMode.video => '视频',
      _ => '楼主',
    };

    return Container(
      key: buttonKey,
      decoration: BoxDecoration(
        color: active ? tokens.accentPrimarySoft : tokens.bgSubtle,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
        border: Border.all(
          color: active ? tokens.accentPrimaryBorder : tokens.borderSubtle,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          TactilePress(
            child: InkWell(
              key: const Key('reader_view_filter_button'),
              onTap: open,
              borderRadius: BorderRadius.horizontal(
                left: const Radius.circular(DejavuThemeTokens.rPill),
                right: active
                    ? Radius.zero
                    : const Radius.circular(DejavuThemeTokens.rPill),
              ),
              child: tight
                  ? Tooltip(
                      message: label,
                      child: SizedBox(
                        width: 38,
                        height: 32,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              shortLabel,
                              maxLines: 1,
                              style: type.uiLabel.copyWith(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: tokens.accentPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    )
                  : Padding(
                      padding: EdgeInsets.fromLTRB(8, 4, active ? 4 : 7, 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            leadingIcon,
                            size: 12,
                            color: active
                                ? tokens.accentPrimary
                                : tokens.inkSecondary,
                          ),
                          const SizedBox(width: 4),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 96),
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: type.uiLabel.copyWith(
                                fontSize: 11.5,
                                fontWeight: active
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: active
                                    ? tokens.accentPrimary
                                    : tokens.inkSecondary,
                              ),
                            ),
                          ),
                          if (!active) ...<Widget>[
                            const SizedBox(width: 2),
                            Icon(
                              FLucideIcons.chevronDown,
                              size: 12,
                              color: tokens.inkMuted,
                            ),
                          ],
                        ],
                      ),
                    ),
            ),
          ),
          if (active)
            InkWell(
              key: const Key('reader_view_filter_clear_btn'),
              onTap: () {
                unawaited(HapticFeedback.selectionClick());
                onClear();
              },
              borderRadius: const BorderRadius.horizontal(
                right: Radius.circular(DejavuThemeTokens.rPill),
              ),
              child: Padding(
                padding: tight
                    ? const EdgeInsets.fromLTRB(2, 10, 10, 10)
                    : const EdgeInsets.fromLTRB(2, 4, 7, 4),
                child: Icon(
                  FLucideIcons.x,
                  size: 12,
                  color: tokens.accentPrimary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ReaderViewFilterBanner extends StatelessWidget {
  const _ReaderViewFilterBanner({
    required this.label,
    required this.onExpandAll,
  });

  final String label;
  final VoidCallback onExpandAll;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: DejavuThemeTokens.maxReadingWidth,
        ),
        child: Container(
          key: const Key('reader_view_filter_banner'),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          decoration: BoxDecoration(
            color: tokens.accentPrimarySoft,
            border: Border(
              bottom: BorderSide(color: tokens.accentPrimaryBorder),
            ),
          ),
          child: Row(
            children: <Widget>[
              Icon(
                FLucideIcons.listFilter,
                size: 13.5,
                color: tokens.accentPrimary,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.uiLabel.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: tokens.accentPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                key: const Key('reader_view_filter_banner_expand'),
                behavior: HitTestBehavior.opaque,
                onTap: onExpandAll,
                child: Text(
                  '展开全部',
                  style: type.uiLabel.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: tokens.accentPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Non-intrusive top focus banner shown when the user selects a highlight color
/// in the Minimap directory so non-matching floors dim in sync across both
/// Minimap and reading canvas.
class _HighlightColorFocusBanner extends StatelessWidget {
  const _HighlightColorFocusBanner({
    required this.color,
    required this.matchCount,
    required this.onClear,
  });

  final HighlightColor color;
  final int matchCount;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final brush = resolveHighlightBrushColor(tokens, color);
    final colorName = resolveHighlightTraditionalName(tokens, color);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: DejavuThemeTokens.maxReadingWidth,
        ),
        child: Container(
          key: const Key('reader_color_focus_banner'),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          decoration: BoxDecoration(
            color: brush.withValues(alpha: tokens.isDark ? 0.14 : 0.10),
            border: Border(
              bottom: BorderSide(
                color: brush.withValues(alpha: tokens.isDark ? 0.34 : 0.28),
              ),
            ),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: brush, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '按色聚焦 · $colorName（$matchCount 条划线）',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.uiLabel.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                key: const Key('reader_color_focus_clear'),
                behavior: HitTestBehavior.opaque,
                onTap: onClear,
                child: Text(
                  '恢复全显',
                  style: type.uiLabel.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: brush,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Non-intrusive top focus banner shown when the user toggles video-floor
/// dimming focus from the Minimap directory / view menu so non-video floors
/// softly dim across both Minimap and reading canvas.
class _VideoFocusBanner extends StatelessWidget {
  const _VideoFocusBanner({
    required this.floorCount,
    required this.videoCount,
    required this.onClear,
  });

  final int floorCount;
  final int videoCount;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final countLabel = videoCount > floorCount
        ? '$floorCount 楼 · $videoCount 条视频'
        : '$floorCount 楼含视频';

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: DejavuThemeTokens.maxReadingWidth,
        ),
        child: Container(
          key: const Key('reader_video_focus_banner'),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          decoration: BoxDecoration(
            color: tokens.semanticWarningSoft,
            border: Border(
              bottom: BorderSide(color: tokens.semanticWarningBorder),
            ),
          ),
          child: Row(
            children: <Widget>[
              Icon(FLucideIcons.play, size: 12, color: tokens.semanticWarning),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '按视频聚焦 · $countLabel',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.uiLabel.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                key: const Key('reader_video_focus_clear'),
                behavior: HitTestBehavior.opaque,
                onTap: onClear,
                child: Text(
                  '恢复全显',
                  style: type.uiLabel.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: tokens.semanticWarning,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UncachedSavedSnapshotCard extends StatelessWidget {
  const _UncachedSavedSnapshotCard({
    super.key,
    required this.note,
    required this.dimImagesInDarkMode,
    required this.mergeConsecutiveImages,
    required this.imageEnvironment,
    required this.onEditNote,
    required this.onLoadPage,
    required this.onLocatePost,
    required this.onOpenImage,
  });

  final LocalPostNote note;
  final bool dimImagesInDarkMode;
  final bool mergeConsecutiveImages;
  final ReaderImageEnvironment imageEnvironment;
  final VoidCallback onEditNote;
  final VoidCallback onLoadPage;
  final ValueChanged<String> onLocatePost;
  final void Function(String heroTag, ImageBlock block) onOpenImage;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final floorLabel = note.floor != null ? '#${note.floor}' : '#?';
    final pageLabel = note.page != null ? '第 ${note.page} 页' : '未加载页';

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: DejavuThemeTokens.maxReadingWidth,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: CustomPaint(
            painter: _DashedBorderPainter(
              color: tokens.accentPrimaryBorder,
              radius: DejavuThemeTokens.rMd,
            ),
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              decoration: BoxDecoration(
                color: tokens.bgSubtle,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(
                        FLucideIcons.shieldCheck,
                        size: 13,
                        color: tokens.accentPrimary,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          '本机离线快照 · $pageLabel',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type.metaMono.copyWith(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: tokens.accentPrimary,
                          ),
                        ),
                      ),
                      Text(
                        floorLabel,
                        style: type.metaMono.copyWith(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: tokens.accentPrimary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: <Widget>[
                      MonogramAvatar(
                        name: note.authorName,
                        seed: note.authorId,
                        size: 24,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          note.authorName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type.uiLabel.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (note.isOp)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.accentPrimarySoft,
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rXs,
                            ),
                            border: Border.all(
                              color: tokens.accentPrimaryBorder,
                            ),
                          ),
                          child: Text(
                            '楼主',
                            style: type.metaMono.copyWith(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: tokens.accentPrimary,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  PostContentView(
                    content: note.content,
                    postId: note.postId,
                    threadId: note.threadId,
                    imageTagPrefix: 'reader_saved_snapshot_${note.postId}_',
                    dimImagesInDarkMode: dimImagesInDarkMode,
                    mergeConsecutiveImages: mergeConsecutiveImages,
                    imageEnvironment: imageEnvironment,
                    onLocatePost: onLocatePost,
                    onOpenImage: onOpenImage,
                  ),
                  if (note.hasNote) ...<Widget>[
                    const SizedBox(height: 10),
                    InkWell(
                      onTap: onEditNote,
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rSm,
                      ),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
                        decoration: BoxDecoration(
                          color: tokens.bgSurface,
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rSm,
                          ),
                          border: Border(
                            left: BorderSide(
                              color: tokens.accentPrimary,
                              width: 2.5,
                            ),
                          ),
                        ),
                        child: Text(
                          note.noteText,
                          style: type.uiLabel.copyWith(
                            fontSize: 13,
                            height: 1.45,
                            color: tokens.inkPrimary,
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      EditorialButton(
                        key: ValueKey<String>(
                          'uncached_snapshot_edit_${note.postId}',
                        ),
                        label: note.hasNote ? '编辑批注' : '写批注',
                        icon: FLucideIcons.penLine,
                        variant: EditorialButtonVariant.ghost,
                        compact: true,
                        onPressed: onEditNote,
                      ),
                      EditorialButton(
                        key: ValueKey<String>(
                          'uncached_snapshot_load_${note.postId}',
                        ),
                        label: note.page != null
                            ? '拉取第 ${note.page} 页原帖 ↗'
                            : '拉取原帖 ↗',
                        variant: EditorialButtonVariant.subtle,
                        compact: true,
                        onPressed: onLoadPage,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect.deflate(0.5));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 7.0) {
        final end = (d + 4.0).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(d, end), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}
