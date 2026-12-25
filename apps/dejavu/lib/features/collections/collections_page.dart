import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:super_sliver_list/super_sliver_list.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/semantic/seed.dart';
import '../../core/providers.dart';
import '../feed/feed_row.dart';
import 'archive_toolbar_widgets.dart';
import '../reader/highlight_widgets.dart';
import '../search/contextual_find_bar.dart';
import 'notes_markdown_export_sheet.dart';
import 'post_note_sheets.dart';

enum _NoteViewMode { grouped, timeline }

/// B1 · L1 Collections & Reading Notes Page ("收藏"):
/// - Dual honest tabs: `主题收藏` (`☁ 4D4Y 同步`) & `楼层笔记` (`🛡 本机快照`)
/// - 0ms instant cross-tab SQLite search with opposite-tab badge highlights & jump CTA
/// - Unified high-density compact rows for both mobile & desktop
/// - Mobile: 3-stop B1 bottom sheet (`54% / 76% / 93%`) reusing `PostContentView`
/// - Desktop: Master-Detail reading desk (`356–380px` left rail + centered `680px` right desk)
class CollectionsPage extends ConsumerStatefulWidget {
  const CollectionsPage({
    super.key,
    this.onBack,
    this.onReturnToFeed,
    this.onOpenThread,
    this.embeddedInDesktopWorkbench = false,
  });

  final VoidCallback? onBack;
  final VoidCallback? onReturnToFeed;
  final ValueChanged<ThreadSelection>? onOpenThread;
  final bool embeddedInDesktopWorkbench;

  @override
  ConsumerState<CollectionsPage> createState() => _CollectionsPageState();
}

class _CollectionsPageState extends ConsumerState<CollectionsPage> {
  int _activeTab = 0; // 0 = 主题收藏, 1 = 楼层笔记
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  String _searchQuery = '';
  bool _findBarOpen = false;

  // Tab 0 filters & sort
  bool _uncaughtOnly = false;
  String? _selectedFavBoardId;
  FavoriteThreadSort _favSort = FavoriteThreadSort.savedOrder;

  // Tab 1 filters & view mode
  bool _annotatedOnly = false;
  String? _selectedNoteBoardId;
  _NoteViewMode _noteViewMode = _NoteViewMode.grouped;
  bool _explicitBookmarkOnly = false;
  HighlightColor? _selectedHighlightColor;
  HighlightOrigin? _origin;
  String? _selectedInitialHighlightId;
  NoteHighlightRailCounts _railCounts = const NoteHighlightRailCounts(
    totalFloors: 0,
    explicitBookmarkFloors: 0,
    totalHighlights: 0,
    colorHighlightCounts: <HighlightColor, int>{},
  );
  StreamSubscription<NoteHighlightRailCounts>? _railCountsSub;
  final Set<String> _collapsedThreadIds = <String>{};

  // Unfiltered per-board counts so selecting one board never hides sibling boards
  List<BoardCollectionCount> _favBoardCounts = const <BoardCollectionCount>[];
  List<BoardCollectionCount> _noteBoardCounts = const <BoardCollectionCount>[];
  StreamSubscription<List<BoardCollectionCount>>? _favBoardCountsSub;
  StreamSubscription<List<BoardCollectionCount>>? _noteBoardCountsSub;

  final GlobalKey _favFilterBtnKey = GlobalKey();
  final GlobalKey _noteFilterBtnKey = GlobalKey();

  // Selection for desktop Master-Detail & keyboard navigation
  String? _selectedNotePostId;
  int _selectedFavoriteIndex = 0;

  // Remote sync & non-intrusive SWR banner state
  bool _syncing = false;
  String? _syncError;
  String? _pendingSwrBanner;
  bool _hasScrolledFavorites = false;
  List<EnrichedFavoriteThread>? _frozenFavorites;
  final ScrollController _favScrollCtrl = ScrollController();
  final ScrollController _groupedNotesScrollCtrl = ScrollController();
  final ListController _groupedNotesListCtrl = ListController();
  String? _pendingScrollToThreadId;
  CollectionsReturnTarget? _returnTarget;

  // and keep the latest values synchronous for J/K & cross-tab counts).
  CollectionsStore? _streamStore;
  String? _favStreamKey;
  StreamSubscription<List<EnrichedFavoriteThread>>? _favSub;
  bool _favLoaded = false;
  String? _noteStreamKey;
  StreamSubscription<List<LocalPostNoteWithHighlights>>? _noteSub;
  bool _noteLoaded = false;
  Set<String> _favoriteIds = const <String>{};
  StreamSubscription<Set<String>>? _favIdsSub;

  // Bottom editorial undo pill
  ({String message, VoidCallback? onUndo, String? actionLabel})? _toast;
  Timer? _toastTimer;

  // Reference to desktop right-hand note detail state for Esc peeling
  final GlobalKey<PostNoteSnapshotDetailPaneState> _detailPaneKey =
      GlobalKey<PostNoteSnapshotDetailPaneState>();
  late final CollectionsKeyboardHandle _keyboardHandle;

  // Latest streamed lists for J/K keyboard stepping
  List<EnrichedFavoriteThread> _latestFavorites =
      const <EnrichedFavoriteThread>[];
  List<LocalPostNoteWithHighlights> _latestNotes =
      const <LocalPostNoteWithHighlights>[];

  void _ensureStreams(CollectionsStore store) {
    final favKey =
        '$_searchQuery|${_selectedFavBoardId ?? ''}|$_uncaughtOnly|${_favSort.name}';
    if (!identical(_streamStore, store) || _favStreamKey != favKey) {
      _favStreamKey = favKey;
      unawaited(_favSub?.cancel());
      _favSub = store
          .watchFavoriteThreads(
            search: _searchQuery,
            boardId: _selectedFavBoardId,
            uncaughtOnly: _uncaughtOnly,
            sort: _favSort,
          )
          .listen((items) {
            if (!mounted) return;
            setState(() {
              _latestFavorites = items;
              _favLoaded = true;
            });
          });
    }
    final noteKey =
        '$_searchQuery|${_selectedNoteBoardId ?? ''}|$_annotatedOnly|$_explicitBookmarkOnly|$_origin|${_selectedHighlightColor?.key ?? ''}';
    if (!identical(_streamStore, store) || _noteStreamKey != noteKey) {
      _noteStreamKey = noteKey;
      unawaited(_noteSub?.cancel());
      _noteSub = store
          .watchNotesWithHighlights(
            search: _searchQuery,
            boardId: _selectedNoteBoardId,
            annotatedOnly: _annotatedOnly,
            explicitBookmarkOnly: _explicitBookmarkOnly,
            highlightColor: _selectedHighlightColor,
            origin: _origin,
          )
          .listen((items) {
            if (!mounted) return;
            setState(() {
              _latestNotes = items;
              _noteLoaded = true;
              if (_pendingScrollToThreadId != null &&
                  _selectedNotePostId == null) {
                final match = items
                    .where((e) => e.note.threadId == _pendingScrollToThreadId)
                    .firstOrNull;
                if (match != null) {
                  _selectedNotePostId = match.note.postId;
                }
              }
            });
            _scheduleScrollToPendingThread();
          });
    }
    if (!identical(_streamStore, store)) {
      unawaited(_favBoardCountsSub?.cancel());
      _favBoardCountsSub = store.watchFavoriteBoardCounts().listen((counts) {
        if (mounted) setState(() => _favBoardCounts = counts);
      });
      unawaited(_noteBoardCountsSub?.cancel());
      _noteBoardCountsSub = store.watchNoteBoardCounts().listen((counts) {
        if (mounted) setState(() => _noteBoardCounts = counts);
      });
      unawaited(_railCountsSub?.cancel());
      _railCountsSub = store.watchNoteHighlightRailCounts().listen((counts) {
        if (mounted) setState(() => _railCounts = counts);
      });
    }
    _streamStore = store;
  }

  @override
  void initState() {
    super.initState();
    _favScrollCtrl.addListener(_onFavScroll);
    _applyLaunchIntentIfAny();
    _registerKeyboardHandle();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_maybeInitialSync());
    });
  }

  @override
  void dispose() {
    _unregisterKeyboardHandle();
    _toastTimer?.cancel();
    unawaited(_favSub?.cancel());
    unawaited(_noteSub?.cancel());
    unawaited(_favIdsSub?.cancel());
    unawaited(_favBoardCountsSub?.cancel());
    unawaited(_noteBoardCountsSub?.cancel());
    unawaited(_railCountsSub?.cancel());
    _favScrollCtrl
      ..removeListener(_onFavScroll)
      ..dispose();
    _groupedNotesScrollCtrl.dispose();
    _groupedNotesListCtrl.dispose();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _onFavScroll() {
    if (_favScrollCtrl.hasClients && _favScrollCtrl.offset > 36) {
      _hasScrolledFavorites = true;
    }
  }

  void _registerKeyboardHandle() {
    _keyboardHandle = ref.read(collectionsKeyboardHandleProvider);
    _keyboardHandle.handleEscape = _handleEscape;
    _keyboardHandle.moveNext = () => _stepSelection(1);
    _keyboardHandle.openFindBar = _openFindBar;
    _keyboardHandle.movePrevious = () => _stepSelection(-1);
  }

  void _unregisterKeyboardHandle() {
    if (_keyboardHandle.handleEscape == _handleEscape) {
      _keyboardHandle.handleEscape = null;
      _keyboardHandle.moveNext = null;
      _keyboardHandle.openFindBar = null;
      _keyboardHandle.movePrevious = null;
    }
  }

  void _openFindBar() {
    if (!_findBarOpen) setState(() => _findBarOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  void _closeFindBar() {
    if (!_findBarOpen) return;
    _searchFocus.unfocus();
    setState(() => _findBarOpen = false);
  }

  bool _handleEscape() {
    if (_detailPaneKey.currentState?.cancelEditingIfActive() == true) {
      return true;
    }
    if (_searchFocus.hasFocus) {
      _searchFocus.unfocus();
      return true;
    }
    if (_findBarOpen) {
      _closeFindBar();
      return true;
    }
    if (_searchQuery.isNotEmpty) {
      _clearSearch();
      return true;
    }
    final backHandler = _effectiveBackHandler();
    if (backHandler != null) {
      backHandler();
      return true;
    }
    return false;
  }

  VoidCallback? _effectiveBackHandler() {
    if (_returnTarget != null && widget.onReturnToFeed != null) {
      return () {
        _returnTarget = null;
        widget.onReturnToFeed!();
      };
    }
    return widget.onBack;
  }

  VoidCallback? _resolveBackCallback() {
    // In desktop workbench mode, only show the explicit back arrow when the
    // user deep-linked in from Feed or Reader so Back takes them straight back.
    if (widget.embeddedInDesktopWorkbench) {
      if (_returnTarget != null && widget.onReturnToFeed != null) {
        return _effectiveBackHandler();
      }
      return null;
    }
    return _effectiveBackHandler();
  }

  void _scheduleScrollToPendingThread({int attempt = 0}) {
    final targetTid = _pendingScrollToThreadId;
    if (targetTid == null || !_noteLoaded || _activeTab != 1) return;
    if (_noteViewMode != _NoteViewMode.grouped) return;
    final groups = _groupNotesByThread(_latestNotes);
    final idx = groups.indexWhere((g) => g.threadId == targetTid);
    if (idx < 0) {
      _pendingScrollToThreadId = null;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _pendingScrollToThreadId != targetTid) return;
      if (_groupedNotesListCtrl.isAttached &&
          _groupedNotesScrollCtrl.hasClients &&
          idx < _groupedNotesListCtrl.numberOfItems) {
        _pendingScrollToThreadId = null;
        _groupedNotesListCtrl.jumpToItem(
          index: idx,
          scrollController: _groupedNotesScrollCtrl,
          alignment: 0.0,
        );
        return;
      }
      if (attempt < 6) {
        _scheduleScrollToPendingThread(attempt: attempt + 1);
      }
    });
  }

  void _stepSelection(int delta) {
    if (_searchFocus.hasFocus ||
        (_detailPaneKey.currentState?.isEditingNote ?? false)) {
      return;
    }
    if (_activeTab == 1) {
      if (_latestNotes.isEmpty) return;
      final ordered = _orderedNotesForDisplay(_latestNotes);
      if (ordered.isEmpty) return;
      final curIdx = ordered.indexWhere(
        (e) => e.note.postId == _selectedNotePostId,
      );
      final nextIdx = curIdx < 0
          ? 0
          : (curIdx + delta).clamp(0, ordered.length - 1);
      setState(() {
        _selectedNotePostId = ordered[nextIdx].note.postId;
        _selectedInitialHighlightId = null;
      });
    } else {
      if (_latestFavorites.isEmpty) return;
      setState(() {
        _selectedFavoriteIndex = (_selectedFavoriteIndex + delta).clamp(
          0,
          _latestFavorites.length - 1,
        );
      });
    }
  }

  void _applyLaunchIntentIfAny() {
    final intent = ref.read(collectionsLaunchIntentProvider);
    if (intent == null) return;
    _activeTab = intent.initialTabIndex.clamp(0, 1);
    _returnTarget = intent.returnTarget;
    if (intent.focusThreadId != null) {
      _noteViewMode = _NoteViewMode.grouped;
      _collapsedThreadIds.remove(intent.focusThreadId);
      _pendingScrollToThreadId = intent.focusThreadId;
      // Reset active filters that might hide the target thread book.
      _searchQuery = '';
      _searchCtrl.clear();
      _annotatedOnly = false;
      _selectedNoteBoardId = null;
      _explicitBookmarkOnly = false;
      _origin = null;
      _selectedHighlightColor = null;
    }
    if (intent.focusPostId != null) {
      _selectedNotePostId = intent.focusPostId;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(collectionsLaunchIntentProvider.notifier).set(null);
        _scheduleScrollToPendingThread();
      }
    });
  }

  bool get _isOffline =>
      ref.read(appDependenciesProvider).networkPolicy.isOffline;

  Future<void> _maybeInitialSync() async {
    final store = ref.read(collectionsStoreProvider);
    if (!store.supportsRemoteFavorites || _isOffline) return;
    final lastSynced = await store.loadLastFavoritesSyncedAt();
    final stale =
        lastSynced == null ||
        DateTime.now().toUtc().difference(lastSynced) >
            const Duration(minutes: 5);
    if (stale && mounted) {
      await _syncRemoteFavorites(userInitiated: false);
    }
  }

  Future<void> _syncRemoteFavorites({required bool userInitiated}) async {
    if (_syncing) return;
    if (_isOffline) {
      if (userInitiated) {
        _showToast('离线模式暂不可同步 4D4Y 远端收藏');
      }
      return;
    }
    final store = ref.read(collectionsStoreProvider);
    if (!store.supportsRemoteFavorites) return;

    // Preserve currently displayed viewport rows during background SWR sync
    // when the user has already scrolled down so the list never jumps abruptly.
    final freezeCurrent =
        !userInitiated && _hasScrolledFavorites && _latestFavorites.isNotEmpty;
    if (freezeCurrent) {
      _frozenFavorites = List<EnrichedFavoriteThread>.of(_latestFavorites);
    }

    setState(() {
      _syncing = true;
      _syncError = null;
    });
    try {
      final result = await store.syncRemoteFavorites();
      if (!mounted) return;
      if (freezeCurrent && result.hasChanges) {
        setState(() {
          _pendingSwrBanner =
              '远端收藏有更新（+${result.addedCount} / -${result.removedCount}）· 点击合入';
        });
      } else {
        setState(() {
          _frozenFavorites = null;
          _pendingSwrBanner = null;
        });
        if (userInitiated) {
          _showToast('已同步 ${result.totalSynced} 条 4D4Y 主题收藏');
        }
      }
    } catch (e) {
      if (!mounted) return;
      final msg = e is ForumException ? e.message : '同步远端收藏失败，请稍后重试';
      setState(() {
        _syncError = msg;
        _frozenFavorites = null;
      });
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  void _applyPendingSwrUpdate() {
    setState(() {
      _frozenFavorites = null;
      _pendingSwrBanner = null;
    });
    if (_favScrollCtrl.hasClients) {
      unawaited(
        _favScrollCtrl.animateTo(
          0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutQuart,
        ),
      );
    }
  }

  void _clearSearch() {
    _searchCtrl.clear();
    _searchFocus.unfocus();
    setState(() => _searchQuery = '');
  }

  void _showToast(String message, {VoidCallback? onUndo, String? actionLabel}) {
    _toastTimer?.cancel();
    setState(() {
      _toast = (
        message: message,
        onUndo: onUndo,
        actionLabel: actionLabel ?? (onUndo != null ? '撤销' : null),
      );
    });
    _toastTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  void _openThread(
    String threadId, {
    required PageLocator locator,
    String? title,
    String? boardId,
    String? authorName,
    int? replyCount,
    bool openReplies = false,
    bool openAiOnEnter = false,
  }) {
    final selection = ThreadSelection(
      threadId: threadId,
      locator: locator,
      initialTitle: title,
      boardId: boardId,
      authorName: authorName,
      replyCount: replyCount,
      openReplies: openReplies,
      openAiOnEnter: openAiOnEnter,
      returnToCollections: true,
    );
    if (widget.onOpenThread != null) {
      widget.onOpenThread!(selection);
    } else {
      ref.read(selectedThreadProvider.notifier).select(selection);
      ref.read(activeNavTabProvider.notifier).set(0);
    }
  }

  Future<void> _removeFavoriteWithUndo(EnrichedFavoriteThread entry) async {
    if (_isOffline) {
      _showToast('离线时暂不可取消 4D4Y 远端收藏');
      return;
    }
    final store = ref.read(collectionsStoreProvider);
    try {
      await store.removeFavoriteThread(entry.threadId, isOffline: _isOffline);
      if (!mounted) return;
      _showToast(
        '已取消收藏「${_truncate(entry.title, 18)}」',
        onUndo: () {
          unawaited(
            store
                .addFavoriteThread(
                  threadId: entry.threadId,
                  title: entry.title,
                  boardId: entry.boardId,
                  boardName: entry.boardName,
                  replyCount: entry.replyCount,
                  lastPostAt: entry.lastPostAt,
                  lastPoster: entry.lastPoster,
                  isOffline: _isOffline,
                )
                .catchError((Object e) {
                  if (mounted) {
                    _showToast(e is ForumException ? e.message : '撤销取消收藏失败');
                  }
                }),
          );
        },
      );
    } catch (e) {
      if (!mounted) return;
      _showToast(e is ForumException ? e.message : '取消收藏失败，已恢复');
    }
  }

  Future<void> _deleteNoteWithUndo(LocalPostNoteWithHighlights entry) async {
    final note = entry.note;
    final highlights = entry.highlights;
    final store = ref.read(collectionsStoreProvider);
    final removed = await store.deletePostNote(note.postId);
    if (!mounted || removed == null) return;
    if (_selectedNotePostId == note.postId) {
      setState(() {
        _selectedNotePostId = null;
        _selectedInitialHighlightId = null;
      });
    }
    final floorText = note.floor != null ? '#${note.floor}' : '该楼';
    _showToast(
      highlights.isNotEmpty
          ? '已移除 $floorText 快照与 ${highlights.length} 条划线'
          : '已移除 $floorText 快照',
      onUndo: () {
        unawaited(store.restorePostNoteWithHighlights(removed, highlights));
      },
    );
  }

  void _jumpFromFavoriteNoteBadge(String threadId) {
    setState(() {
      _activeTab = 1;
      _noteViewMode = _NoteViewMode.grouped;
      _collapsedThreadIds.remove(threadId);
      _pendingScrollToThreadId = threadId;
      _annotatedOnly = false;
      _selectedNoteBoardId = null;
      _explicitBookmarkOnly = false;
      _origin = null;
      _selectedHighlightColor = null;
    });
    final match = _latestNotes
        .where((e) => e.note.threadId == threadId)
        .firstOrNull;
    if (match != null) {
      setState(() {
        _selectedNotePostId = match.note.postId;
        _selectedInitialHighlightId = null;
      });
    }
    _scheduleScrollToPendingThread();
  }

  List<LocalPostNoteWithHighlights> _orderedNotesForDisplay(
    List<LocalPostNoteWithHighlights> entries,
  ) {
    if (_noteViewMode == _NoteViewMode.timeline) return entries;
    final grouped = _groupNotesByThread(entries);
    return <LocalPostNoteWithHighlights>[
      for (final book in grouped)
        if (!_collapsedThreadIds.contains(book.threadId)) ...book.entries,
    ];
  }

  List<_NoteBookGroup> _groupNotesByThread(
    List<LocalPostNoteWithHighlights> entries,
  ) {
    final byThread = <String, List<LocalPostNoteWithHighlights>>{};
    for (final item in entries) {
      (byThread[item.note.threadId] ??= <LocalPostNoteWithHighlights>[]).add(
        item,
      );
    }
    final groups = <_NoteBookGroup>[];
    for (final entry in byThread.entries) {
      final list = List<LocalPostNoteWithHighlights>.of(entry.value)
        ..sort((a, b) {
          final fa = a.note.floor ?? 1 << 20;
          final fb = b.note.floor ?? 1 << 20;
          if (fa != fb) return fa.compareTo(fb);
          return a.note.savedAt.compareTo(b.note.savedAt);
        });
      final latestSaved = list.fold<DateTime>(
        list.first.note.savedAt,
        (best, item) =>
            item.note.savedAt.isAfter(best) ? item.note.savedAt : best,
      );
      final annotatedCount = list.where((e) => e.hasAnyNote).length;
      final colorCounts = <HighlightColor, int>{
        for (final c in HighlightColor.values) c: 0,
      };
      var totalHl = 0;
      for (final item in list) {
        for (final hl in item.highlights) {
          colorCounts[hl.color] = (colorCounts[hl.color] ?? 0) + 1;
          totalHl++;
        }
      }
      final first = list.first.note;
      groups.add(
        _NoteBookGroup(
          threadId: entry.key,
          threadTitle: first.threadTitle.isNotEmpty
              ? first.threadTitle
              : '主题 #${entry.key}',
          boardName: first.boardName,
          entries: list,
          annotatedCount: annotatedCount,
          totalHighlights: totalHl,
          colorCounts: colorCounts,
          latestSavedAt: latestSaved,
        ),
      );
    }
    groups.sort((a, b) => b.latestSavedAt.compareTo(a.latestSavedAt));
    return groups;
  }

  @override
  Widget build(BuildContext context) {
    // React to deep-link intents even when CollectionsPage is already mounted.
    final pendingIntent = ref.watch(collectionsLaunchIntentProvider);
    if (pendingIntent != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          _activeTab = pendingIntent.initialTabIndex.clamp(0, 1);
          _returnTarget = pendingIntent.returnTarget;
          if (pendingIntent.focusThreadId != null) {
            _noteViewMode = _NoteViewMode.grouped;
            _collapsedThreadIds.remove(pendingIntent.focusThreadId);
            _pendingScrollToThreadId = pendingIntent.focusThreadId;
            _searchQuery = '';
            _searchCtrl.clear();
            _annotatedOnly = false;
            _selectedNoteBoardId = null;
            _explicitBookmarkOnly = false;
            _origin = null;
            _selectedHighlightColor = null;
            if (pendingIntent.focusPostId == null) {
              final match = _latestNotes
                  .where((e) => e.note.threadId == pendingIntent.focusThreadId)
                  .firstOrNull;
              if (match != null) {
                _selectedNotePostId = match.note.postId;
                _selectedInitialHighlightId = null;
              } else {
                _selectedNotePostId = null;
              }
            }
          }
          if (pendingIntent.focusPostId != null) {
            _selectedNotePostId = pendingIntent.focusPostId;
          }
        });
        ref.read(collectionsLaunchIntentProvider.notifier).set(null);
        _scheduleScrollToPendingThread();
      });
    }

    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final store = ref.watch(collectionsStoreProvider);
    final favIds = _favoriteIds;
    final offline = _isOffline;

    _ensureStreams(store);
    _favIdsSub ??= store.watchFavoriteThreadIds().listen((ids) {
      if (mounted) setState(() => _favoriteIds = ids);
    });
    final displayFavs = _frozenFavorites ?? _latestFavorites;
    final notes = _latestNotes;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyJ): () => _stepSelection(1),
        const SingleActivator(LogicalKeyboardKey.keyK): () =>
            _stepSelection(-1),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _stepSelection(1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _stepSelection(-1),
        const SingleActivator(LogicalKeyboardKey.escape): _handleEscape,
      },
      child: ColoredBox(
        color: tokens.bgCanvas,
        child: SafeArea(
          top: !widget.embeddedInDesktopWorkbench,
          bottom: false,
          child: Stack(
            children: <Widget>[
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _buildTopBar(tokens, type, offline: offline),
                  _buildSearchBar(
                    tokens,
                    type,
                    activeCount: _activeTab == 0
                        ? displayFavs.length
                        : notes.length,
                  ),
                  _buildDualTabs(
                    tokens,
                    type,
                    favCount: displayFavs.length,
                    noteCount: notes.length,
                    hasQuery: _searchQuery.trim().isNotEmpty,
                  ),
                  Expanded(
                    child: _activeTab == 0
                        ? _buildFavoritesTab(
                            tokens: tokens,
                            type: type,
                            favorites: displayFavs,
                            loading: !_favLoaded && displayFavs.isEmpty,
                            offline: offline,
                            oppositeMatches: notes.length,
                          )
                        : _buildNotesTab(
                            tokens: tokens,
                            type: type,
                            notes: notes,
                            loading: !_noteLoaded && notes.isEmpty,
                            favIds: favIds,
                            oppositeMatches: displayFavs.length,
                          ),
                  ),
                ],
              ),

              // Non-intrusive bottom dark-ink undo capsule
              if (_toast != null)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 18,
                  child: Center(
                    child: _CollectionsToastPill(
                      key: const Key('collections_undo_toast'),
                      message: _toast!.message,
                      actionLabel: _toast!.actionLabel,
                      onAction: _toast!.onUndo == null
                          ? null
                          : () {
                              final fn = _toast!.onUndo!;
                              setState(() => _toast = null);
                              fn();
                            },
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required bool offline,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Row(
        children: <Widget>[
          if (_resolveBackCallback() case final onBack?) ...<Widget>[
            IconButton(
              key: const Key('collections_back_btn'),
              tooltip: _returnTarget == CollectionsReturnTarget.reader
                  ? '返回帖子正文'
                  : _returnTarget == CollectionsReturnTarget.feed
                  ? '返回版块'
                  : '返回',
              onPressed: onBack,
              icon: Icon(
                FLucideIcons.arrowLeft,
                size: 18,
                color: tokens.inkPrimary,
              ),
              visualDensity: VisualDensity.compact,
            ),
            const SizedBox(width: 4),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'COLLECTIONS',
                  style: type.microCaps.copyWith(color: tokens.inkMuted),
                ),
                Text(
                  '收藏',
                  style: type.sectionHeading.copyWith(color: tokens.inkPrimary),
                ),
              ],
            ),
          ),
          if (_activeTab == 0)
            EditorialButton(
              key: const Key('collections_sync_btn'),
              label: _syncing ? '同步中' : '同步',
              icon: FLucideIcons.refreshCw,
              variant: EditorialButtonVariant.subtle,
              compact: true,
              onPressed: (offline || _syncing)
                  ? null
                  : () => _syncRemoteFavorites(userInitiated: true),
            )
          else
            Container(
              key: const Key('collections_permanent_badge'),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: tokens.bgSubtle,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
                border: Border.all(color: tokens.borderSubtle),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    FLucideIcons.shieldCheck,
                    size: 12,
                    color: tokens.inkSecondary,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '永久快照',
                    style: type.metaMono.copyWith(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(width: 6),
          EditorialSearchAnchorButton(
            buttonKey: const Key('collections_find_toggle_btn'),
            active: _findBarOpen,
            hasActiveQuery: _searchQuery.trim().isNotEmpty,
            tooltip: '在收藏与笔记中查找 (Ctrl+F)',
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

  Widget _buildSearchBar(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required int activeCount,
  }) {
    final hasQuery = _searchQuery.trim().isNotEmpty;
    void promoteToGlobal() {
      ref
          .read(globalSearchLauncherProvider)
          .openSearch
          ?.call(initialQuery: _searchQuery.trim());
    }

    if (_findBarOpen) {
      return EditorialContextualFindBar(
        scopeLabel: '收藏/笔记',
        fieldKey: const Key('collections_search_field'),
        clearKey: const Key('collections_search_clear'),
        closeKey: const Key('collections_search_close'),
        promoteKey: const Key('collections_search_promote_global'),
        controller: _searchCtrl,
        focusNode: _searchFocus,
        query: _searchQuery,
        hintText: '筛选标题、作者、版块、正文摘录、批注或 #楼号…',
        statusText: hasQuery ? '$activeCount 项' : null,
        onChanged: (value) => setState(() => _searchQuery = value),
        onClear: _clearSearch,
        onClose: _closeFindBar,
        onPromoteToGlobalSearch: promoteToGlobal,
      );
    }
    if (hasQuery) {
      return EditorialActiveFilterReminderStrip(
        scopeLabel: '收藏/笔记',
        query: _searchQuery.trim(),
        resultSummary: '$activeCount 项',
        onEdit: _openFindBar,
        onClear: _clearSearch,
        onPromoteToGlobalSearch: promoteToGlobal,
      );
    }
    return const SizedBox.shrink();
  }

  Widget _buildDualTabs(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required int favCount,
    required int noteCount,
    required bool hasQuery,
  }) {
    Widget buildTab({
      required int index,
      required String title,
      required String subtitle,
      required IconData subIcon,
      required int count,
    }) {
      final selected = _activeTab == index;
      final highlightOpposite = hasQuery && !selected && count > 0;
      final tabKey = index == 0
          ? 'collections_tab_favorites'
          : 'collections_tab_notes';
      final countKey = index == 0
          ? 'collections_tab_fav_count'
          : 'collections_tab_note_count';

      return Expanded(
        child: InkWell(
          key: Key(tabKey),
          onTap: () {
            _searchFocus.unfocus();
            setState(() => _activeTab = index);
          },
          child: Container(
            padding: const EdgeInsets.fromLTRB(6, 8, 6, 8),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: selected ? tokens.accentPrimary : Colors.transparent,
                  width: 2,
                ),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.uiLabel.copyWith(
                          fontSize: 13,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: selected
                              ? tokens.inkPrimary
                              : tokens.inkSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Container(
                      key: Key(countKey),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: highlightOpposite
                            ? tokens.accentPrimary
                            : (selected
                                  ? tokens.accentPrimarySoft
                                  : tokens.bgSubtle),
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rPill,
                        ),
                        border: Border.all(
                          color: highlightOpposite
                              ? tokens.accentPrimary
                              : (selected
                                    ? tokens.accentPrimaryBorder
                                    : tokens.borderSubtle),
                        ),
                      ),
                      child: Text(
                        '$count',
                        style: type.metaMono.copyWith(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: highlightOpposite
                              ? tokens.inkOnAccent
                              : (selected
                                    ? tokens.accentPrimary
                                    : tokens.inkMuted),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Icon(subIcon, size: 10, color: tokens.inkMuted),
                    const SizedBox(width: 3),
                    Flexible(
                      child: Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.metaMono.copyWith(
                          fontSize: 9.5,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Row(
        children: <Widget>[
          buildTab(
            index: 0,
            title: '主题收藏',
            subtitle: '4D4Y 同步',
            subIcon: FLucideIcons.cloud,
            count: favCount,
          ),
          buildTab(
            index: 1,
            title: '楼层笔记',
            subtitle: '本机快照',
            subIcon: FLucideIcons.shieldCheck,
            count: noteCount,
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Tab 0: 主题收藏 (4D4Y Sync)
  // ---------------------------------------------------------------------------

  Widget _buildFavoritesTab({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required List<EnrichedFavoriteThread> favorites,
    required bool loading,
    required bool offline,
    required int oppositeMatches,
  }) {
    final catalog = ref.watch(boardCatalogProvider);
    final adapter = ref.watch(forumAdapterProvider);
    final avatarCache = ref.watch(avatarCacheProvider);
    final trade = ref.watch(tradeExtensionProvider);

    final activeFilterCount =
        (_uncaughtOnly ? 1 : 0) + (_selectedFavBoardId != null ? 1 : 0);
    String favFilterLabel() {
      if (activeFilterCount == 0) return '全部筛选';
      if (activeFilterCount == 1) {
        if (_uncaughtOnly) return '未追平';
        final match = _favBoardCounts
            .where((b) => b.boardId == _selectedFavBoardId)
            .firstOrNull;
        return match?.boardName ?? catalog.label(_selectedFavBoardId!);
      }
      return '已筛选 · $activeFilterCount';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Symmetrical dual-button minimal toolbar (`[全部筛选 ▾]` | `[收藏序 | 末回序]`)
        Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: tokens.bgCanvas,
            border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Flexible(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Flexible(
                      child: EditorialToolbarDropdownButton(
                        key: const Key('collections_fav_filter_btn'),
                        anchorKey: _favFilterBtnKey,
                        icon: FLucideIcons.listFilter,
                        label: favFilterLabel(),
                        active: activeFilterCount > 0,
                        onTap: () => unawaited(_showFavFilterMenu(context)),
                      ),
                    ),
                    if (activeFilterCount > 0 &&
                        MediaQuery.sizeOf(context).width >= 420) ...<Widget>[
                      const SizedBox(width: 6),
                      GestureDetector(
                        key: const Key('collections_fav_filter_reset_inline'),
                        onTap: () => setState(() {
                          _uncaughtOnly = false;
                          _selectedFavBoardId = null;
                        }),
                        child: Text(
                          '清空',
                          style: type.uiLabel.copyWith(
                            fontSize: 11.5,
                            color: tokens.inkMuted,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              EditorialDualSegmentToggle<FavoriteThreadSort>(
                key: const Key('collections_fav_sort_toggle'),
                value: _favSort,
                firstValue: FavoriteThreadSort.savedOrder,
                firstLabel: '收藏序',
                firstKey: const Key('collections_fav_sort_saved'),
                secondValue: FavoriteThreadSort.lastReply,
                secondLabel: '末回序',
                secondKey: const Key('collections_fav_sort_reply'),
                onChanged: (next) => setState(() => _favSort = next),
              ),
            ],
          ),
        ),

        if (offline)
          EditorialStatusBanner(
            key: const Key('collections_offline_banner'),
            message: '离线模式 · 展示上次同步缓存',
            tone: EditorialBannerTone.warn,
            actionLabel: '重试',
            onAction: () => _syncRemoteFavorites(userInitiated: true),
          )
        else if (_syncError != null)
          EditorialStatusBanner(
            message: _syncError!,
            tone: EditorialBannerTone.warn,
            actionLabel: '重试',
            onAction: () => _syncRemoteFavorites(userInitiated: true),
          ),

        if (_pendingSwrBanner != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: tokens.accentPrimarySoft,
              border: Border(
                bottom: BorderSide(color: tokens.accentPrimaryBorder),
              ),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    _pendingSwrBanner!,
                    style: type.uiLabel.copyWith(
                      fontSize: 12.5,
                      color: tokens.accentPrimary,
                    ),
                  ),
                ),
                EditorialButton(
                  label: '更新视图',
                  variant: EditorialButtonVariant.primary,
                  compact: true,
                  onPressed: _applyPendingSwrUpdate,
                ),
              ],
            ),
          ),

        Expanded(
          child: ColoredBox(
            color: tokens.bgSurface,
            child: loading
                ? _buildSkeletonList()
                : favorites.isEmpty
                ? _buildEmptyOrCrossTabState(
                    tokens: tokens,
                    type: type,
                    isFavoritesTab: true,
                    hasQuery: _searchQuery.trim().isNotEmpty,
                    oppositeMatches: oppositeMatches,
                    offline: offline,
                  )
                : ListView.builder(
                    controller: _favScrollCtrl,
                    itemCount: favorites.length,
                    itemBuilder: (context, index) {
                      final fav = favorites[index];
                      final summary = fav.toThreadSummary();
                      final readState = fav.isUnread
                          ? ThreadReadVisualState.neverRead
                          : (fav.hasNewReplies
                                ? ThreadReadVisualState.hasNewReplies
                                : ThreadReadVisualState.caughtUp);
                      final highlighted =
                          DejavuMotion.isDesktopPlatform() &&
                          index == _selectedFavoriteIndex;

                      return EditorialFeedRow(
                        key: ValueKey<String>('favorite_row_${fav.threadId}'),
                        thread: summary,
                        readState: readState,
                        selected: false,
                        highlighted: highlighted,
                        hasAiSummary: fav.hasAiSummary,
                        avatarCache: avatarCache,
                        avatarUri:
                            fav.hasLocalMeta &&
                                (fav.authorId?.isNotEmpty ?? false)
                            ? adapter.avatarUri(fav.authorId!)
                            : null,
                        tradeExtension: trade,
                        boardBadgeLabel: fav.boardName.isNotEmpty
                            ? fav.boardName
                            : catalog.label(fav.boardId),
                        uncachedRemoteMeta: !fav.hasLocalMeta,
                        noteCount: fav.noteCount,
                        onTapNoteCount: fav.noteCount > 0
                            ? () => _jumpFromFavoriteNoteBadge(fav.threadId)
                            : null,
                        isFavorited: true,
                        showFavoriteIndicator: false,
                        onToggleFavorite: offline
                            ? null
                            : () => _removeFavoriteWithUndo(fav),
                        enableSwipeActions: !offline,
                        swipeEndActionOverride: offline
                            ? null
                            : SwipeActionConfig(
                                icon: FLucideIcons.bookmarkMinus,
                                label: '取消收藏',
                                accentColor: tokens.semanticDanger,
                                onTriggered: () => _removeFavoriteWithUndo(fav),
                              ),
                        onOpenThread: () => _openThread(
                          fav.threadId,
                          locator: threadTitleLocator(ref, fav.lastReadPostId),
                          title: fav.title,
                          boardId: fav.boardId,
                          authorName: fav.authorName,
                          replyCount: fav.replyCount,
                        ),
                        onOpenReplies: () => _openThread(
                          fav.threadId,
                          locator: fav.replyCount > 0
                              ? const LastPage()
                              : const PageNumber(1),
                          title: fav.title,
                          boardId: fav.boardId,
                          authorName: fav.authorName,
                          replyCount: fav.replyCount,
                          openReplies: true,
                        ),
                        onPrefetchIntent: () {},
                        onFindSimilar: () => ref
                            .read(globalSearchLauncherProvider)
                            .openSimilar
                            ?.call(
                              ThreadSeed(
                                threadId: summary.id,
                                title: summary.title,
                              ),
                            ),
                        onCopyLink: () {
                          unawaited(
                            Clipboard.setData(
                              ClipboardData(
                                text: adapter
                                    .threadWebUri(fav.threadId)
                                    .toString(),
                              ),
                            ),
                          );
                          _showToast('已复制帖子链接');
                        },
                        onOpenInBrowser: () {
                          unawaited(
                            launchUrl(
                              adapter.threadWebUri(fav.threadId),
                              mode: LaunchMode.externalApplication,
                            ),
                          );
                        },
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Tab 1: 楼层笔记 (Local Permanent Snapshots + L1 Notes)
  // ---------------------------------------------------------------------------

  Widget _buildNotesTab({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required List<LocalPostNoteWithHighlights> notes,
    required bool loading,
    required Set<String> favIds,
    required int oppositeMatches,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMasterDetail = constraints.maxWidth >= 700;
        final ordered = _orderedNotesForDisplay(notes);

        // Keep desktop right-hand reading desk synced to a valid selection.
        LocalPostNoteWithHighlights? selectedEntry;
        if (isMasterDetail && ordered.isNotEmpty) {
          selectedEntry =
              ordered
                  .where((e) => e.note.postId == _selectedNotePostId)
                  .firstOrNull ??
              ordered.first;
        }
        final selectedNote = selectedEntry?.note;
        final activeNoteFilterCount =
            (_annotatedOnly ? 1 : 0) + (_selectedNoteBoardId != null ? 1 : 0);
        String noteFilterLabel() {
          if (activeNoteFilterCount == 0) return '全部筛选';
          if (activeNoteFilterCount == 1) {
            if (_annotatedOnly) return '有批注';
            final match = _noteBoardCounts
                .where((b) => b.boardId == _selectedNoteBoardId)
                .firstOrNull;
            return match?.boardName ??
                ref.read(boardCatalogProvider).label(_selectedNoteBoardId!);
          }
          return '已筛选 · $activeNoteFilterCount';
        }

        final listColumn = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // Symmetrical dual-button minimal toolbar (`[全部筛选 ▾]` | `[归册 | 时间]`)
            Container(
              constraints: const BoxConstraints(minHeight: 40),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: tokens.bgCanvas,
                border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Flexible(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Flexible(
                          child: EditorialToolbarDropdownButton(
                            key: const Key('collections_note_filter_btn'),
                            anchorKey: _noteFilterBtnKey,
                            icon: FLucideIcons.listFilter,
                            label: noteFilterLabel(),
                            active: activeNoteFilterCount > 0,
                            onTap: () =>
                                unawaited(_showNoteFilterMenu(context)),
                          ),
                        ),
                        if (activeNoteFilterCount > 0 &&
                            constraints.maxWidth >= 360) ...<Widget>[
                          const SizedBox(width: 6),
                          GestureDetector(
                            key: const Key(
                              'collections_note_filter_reset_inline',
                            ),
                            onTap: () => setState(() {
                              _annotatedOnly = false;
                              _selectedNoteBoardId = null;
                            }),
                            child: Text(
                              '清空',
                              style: type.uiLabel.copyWith(
                                fontSize: 11.5,
                                color: tokens.inkMuted,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  EditorialDualSegmentToggle<_NoteViewMode>(
                    value: _noteViewMode,
                    firstValue: _NoteViewMode.grouped,
                    firstLabel: '归册',
                    firstKey: const Key('collections_note_mode_grouped'),
                    secondValue: _NoteViewMode.timeline,
                    secondLabel: '时间',
                    secondKey: const Key('collections_note_mode_timeline'),
                    onChanged: (next) => setState(() => _noteViewMode = next),
                  ),
                ],
              ),
            ),

            // Ultra-slim "Type × 4 Pure Colors" quick-filter rail (shown only when highlights exist).
            if (_railCounts.totalHighlights > 0)
              _NotesColorQuickFilterRail(
                counts: _railCounts,
                explicitBookmarkOnly: _explicitBookmarkOnly,
                selectedColor: _selectedHighlightColor,
                origin: _origin,
                onOrigin: (origin) => setState(() {
                  _origin = origin;
                  _explicitBookmarkOnly = false;
                  _selectedHighlightColor = null;
                }),
                onSelectAll: () => setState(() {
                  _explicitBookmarkOnly = false;
                  _origin = null;
                  _selectedHighlightColor = null;
                }),
                onSelectExplicitOnly: () => setState(() {
                  _origin = null;
                  _explicitBookmarkOnly = !_explicitBookmarkOnly;
                  if (_explicitBookmarkOnly) _selectedHighlightColor = null;
                }),
                onSelectColor: (color) => setState(() {
                  _selectedHighlightColor = _selectedHighlightColor == color
                      ? null
                      : color;
                  if (_selectedHighlightColor != null) {
                    _explicitBookmarkOnly = false;
                  }
                }),
              ),

            Expanded(
              child: loading
                  ? _buildSkeletonList()
                  : notes.isEmpty
                  ? _buildEmptyOrCrossTabState(
                      tokens: tokens,
                      type: type,
                      isFavoritesTab: false,
                      hasQuery: _searchQuery.trim().isNotEmpty,
                      oppositeMatches: oppositeMatches,
                      offline: false,
                    )
                  : _buildNotesList(
                      tokens: tokens,
                      type: type,
                      notes: notes,
                      favIds: favIds,
                      isMasterDetail: isMasterDetail,
                      selectedPostId: selectedNote?.postId,
                    ),
            ),
          ],
        );

        if (!isMasterDetail) {
          return listColumn;
        }

        final leftWidth = (constraints.maxWidth * 0.38).clamp(320.0, 380.0);
        final siblings = selectedNote == null
            ? const <LocalPostNote>[]
            : (notes
                  .where((e) => e.note.threadId == selectedNote.threadId)
                  .map((e) => e.note)
                  .toList()
                ..sort(
                  (a, b) => (a.floor ?? 1 << 20).compareTo(b.floor ?? 1 << 20),
                ));
        final selectedIdx = selectedNote == null
            ? -1
            : ordered.indexWhere((e) => e.note.postId == selectedNote.postId);

        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SizedBox(width: leftWidth, child: listColumn),
            Container(width: 1, color: tokens.borderSubtle),
            Expanded(
              child: selectedNote == null
                  ? const EditorialEmptyState(
                      icon: FLucideIcons.bookMarked,
                      title: '选择一条楼层笔记精读',
                      subtitle: '左侧可按归册或时间检索本机永久快照',
                    )
                  : PostNoteSnapshotDetailPane(
                      key: _detailPaneKey,
                      initialNote: selectedNote,
                      siblingNotes: siblings,
                      initialExpandedHighlightId: _selectedInitialHighlightId,
                      onSelectSibling: (sib) => setState(() {
                        _selectedNotePostId = sib.postId;
                        _selectedInitialHighlightId = null;
                      }),
                      onPreviousItem: selectedIdx > 0
                          ? () => setState(() {
                              _selectedNotePostId =
                                  ordered[selectedIdx - 1].note.postId;
                              _selectedInitialHighlightId = null;
                            })
                          : null,
                      onNextItem:
                          selectedIdx >= 0 && selectedIdx < ordered.length - 1
                          ? () => setState(() {
                              _selectedNotePostId =
                                  ordered[selectedIdx + 1].note.postId;
                              _selectedInitialHighlightId = null;
                            })
                          : null,
                      onJumpToLivePost: _jumpToNoteLiveFloor,
                      isSheet: false,
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildNotesList({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required List<LocalPostNoteWithHighlights> notes,
    required Set<String> favIds,
    required bool isMasterDetail,
    required String? selectedPostId,
  }) {
    if (_noteViewMode == _NoteViewMode.timeline) {
      return ListView.builder(
        itemCount: notes.length,
        itemBuilder: (context, index) {
          final entry = notes[index];
          return _CompactNoteRow(
            entry: entry,
            focusedHighlightColor: _selectedHighlightColor,
            origin: _origin,
            showSourceTitle: true,
            selected: isMasterDetail && entry.note.postId == selectedPostId,
            highlightQuery: _searchQuery,
            onTap: () => _handleTapNote(entry, notes, isMasterDetail),
            onTapHighlight: (hl) => _handleTapNote(
              entry,
              notes,
              isMasterDetail,
              initialHighlightId: hl.id,
            ),
            onEditNote: () => _openQuickNoteEditor(entry.note),
            onJumpLive: () => _jumpToNoteLiveFloor(entry.note),
            onDelete: () => _deleteNoteWithUndo(entry),
          );
        },
      );
    }

    // Grouped by thread ("归册") as recessed folio cards on bgCanvas.
    // Uses SuperListView.builder (not .separated, which interleaves separators
    // at odd child indices and breaks 1:1 ListController.jumpToItem indices!)
    // so deep links from Feed note badges and Reader minimap directory jump
    // accurately and pin the target thread book to the top edge of the list.
    final groups = _groupNotesByThread(notes);
    return LayoutBuilder(
      builder: (context, box) {
        final hPad = box.maxWidth <= 340 ? 8.0 : 10.0;
        return SuperListView.builder(
          key: const Key('collections_grouped_notes_list'),
          controller: _groupedNotesScrollCtrl,
          listController: _groupedNotesListCtrl,
          padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 10),
          itemCount: groups.length,
          itemBuilder: (context, index) {
            final group = groups[index];
            final collapsed = _collapsedThreadIds.contains(group.threadId);
            final card = _FolioBookCard(
              key: ValueKey<String>('note_book_card_${group.threadId}'),
              group: group,
              collapsed: collapsed,
              isSyncedFavorite: favIds.contains(group.threadId),
              onToggle: () => setState(() {
                if (collapsed) {
                  _collapsedThreadIds.remove(group.threadId);
                } else {
                  _collapsedThreadIds.add(group.threadId);
                }
              }),
              onExportMarkdown: () => unawaited(
                showThreadNotesMarkdownExportSheet(
                  context: context,
                  ref: ref,
                  threadId: group.threadId,
                  threadTitle: group.threadTitle,
                  boardName: group.boardName,
                ),
              ),
              rowBuilder: (entry, isLast) => _CompactNoteRow(
                entry: entry,
                focusedHighlightColor: _selectedHighlightColor,
                origin: _origin,
                showSourceTitle: false,
                showBottomBorder: !isLast,
                selected: isMasterDetail && entry.note.postId == selectedPostId,
                highlightQuery: _searchQuery,
                onTap: () => _handleTapNote(entry, notes, isMasterDetail),
                onTapHighlight: (hl) => _handleTapNote(
                  entry,
                  notes,
                  isMasterDetail,
                  initialHighlightId: hl.id,
                ),
                onEditNote: () => _openQuickNoteEditor(entry.note),
                onJumpLive: () => _jumpToNoteLiveFloor(entry.note),
                onDelete: () => _deleteNoteWithUndo(entry),
              ),
            );
            if (index == groups.length - 1) return card;
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: card,
            );
          },
        );
      },
    );
  }

  Future<void> _showFavFilterMenu(BuildContext context) async {
    final profile = DejavuLayoutProfile.of(context);
    final isWide =
        profile.usesMasterDetail && !profile.prefersFullscreenCompactModals;
    final anchorRect = editorialAnchorRectFromContext(
      _favFilterBtnKey.currentContext,
    );

    Widget buildBody(VoidCallback close) {
      return StatefulBuilder(
        builder: (ctx, setLocal) {
          final hasActive = _uncaughtOnly || _selectedFavBoardId != null;
          return EditorialArchiveFilterMenuBody(
            sectionTitle: '阅读状态',
            statusOptions:
                <({Key key, String label, bool selected, VoidCallback onTap})>[
                  (
                    key: const Key('collections_fav_filter_all_status'),
                    label: '全部收藏',
                    selected: !_uncaughtOnly,
                    onTap: () {
                      setState(() => _uncaughtOnly = false);
                      setLocal(() {});
                    },
                  ),
                  (
                    key: const Key('collections_fav_filter_uncaught'),
                    label: '仅看未追平（有新回复）',
                    selected: _uncaughtOnly,
                    onTap: () {
                      setState(() => _uncaughtOnly = true);
                      setLocal(() {});
                    },
                  ),
                ],
            boardCounts: _favBoardCounts,
            selectedBoardId: _selectedFavBoardId,
            isBoardHidden: (bid) => !ref.read(isBoardVisibleProvider)(bid),
            onSelectBoard: (bid) {
              setState(() => _selectedFavBoardId = bid);
              setLocal(() {});
            },
            hasActiveFilters: hasActive,
            onReset: () {
              setState(() {
                _uncaughtOnly = false;
                _selectedFavBoardId = null;
              });
              close();
            },
          );
        },
      );
    }

    if (isWide) {
      await showEditorialAnchoredPopover<void>(
        context: context,
        anchorRect: anchorRect,
        width: 280,
        margin: 12,
        gap: 6,
        align: EditorialPopoverHorizontalAlign.left,
        barrierLabel: '关闭收藏筛选',
        surfaceKey: const Key('collections_fav_filter_popover'),
        padding: const EdgeInsets.all(12),
        builder: (popCtx, close) => buildBody(close),
      );
      return;
    }

    await showEditorialAdaptiveSheet<void>(
      context: context,
      builder: (sheetCtx, _) => EditorialSheetContainer(
        title: '筛选主题收藏',
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Material(
          type: MaterialType.transparency,
          child: buildBody(() => Navigator.of(sheetCtx).pop()),
        ),
      ),
    );
  }

  Future<void> _showNoteFilterMenu(BuildContext context) async {
    final profile = DejavuLayoutProfile.of(context);
    final isWide =
        profile.usesMasterDetail && !profile.prefersFullscreenCompactModals;
    final anchorRect = editorialAnchorRectFromContext(
      _noteFilterBtnKey.currentContext,
    );

    Widget buildBody(VoidCallback close) {
      return StatefulBuilder(
        builder: (ctx, setLocal) {
          final hasActive = _annotatedOnly || _selectedNoteBoardId != null;
          return EditorialArchiveFilterMenuBody(
            sectionTitle: '批注状态',
            statusOptions:
                <({Key key, String label, bool selected, VoidCallback onTap})>[
                  (
                    key: const Key('collections_note_filter_all'),
                    label: '全部楼层快照',
                    selected: !_annotatedOnly,
                    onTap: () {
                      setState(() => _annotatedOnly = false);
                      setLocal(() {});
                    },
                  ),
                  (
                    key: const Key('collections_note_filter_annotated'),
                    label: '仅看有批注',
                    selected: _annotatedOnly,
                    onTap: () {
                      setState(() => _annotatedOnly = true);
                      setLocal(() {});
                    },
                  ),
                ],
            boardCounts: _noteBoardCounts,
            selectedBoardId: _selectedNoteBoardId,
            isBoardHidden: (bid) => !ref.read(isBoardVisibleProvider)(bid),
            onSelectBoard: (bid) {
              setState(() => _selectedNoteBoardId = bid);
              setLocal(() {});
            },
            hasActiveFilters: hasActive,
            onReset: () {
              setState(() {
                _annotatedOnly = false;
                _selectedNoteBoardId = null;
              });
              close();
            },
          );
        },
      );
    }

    if (isWide) {
      await showEditorialAnchoredPopover<void>(
        context: context,
        anchorRect: anchorRect,
        width: 280,
        margin: 12,
        gap: 6,
        align: EditorialPopoverHorizontalAlign.left,
        barrierLabel: '关闭笔记筛选',
        surfaceKey: const Key('collections_note_filter_popover'),
        padding: const EdgeInsets.all(12),
        builder: (popCtx, close) => buildBody(close),
      );
      return;
    }

    await showEditorialAdaptiveSheet<void>(
      context: context,
      builder: (sheetCtx, _) => EditorialSheetContainer(
        title: '筛选楼层笔记',
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Material(
          type: MaterialType.transparency,
          child: buildBody(() => Navigator.of(sheetCtx).pop()),
        ),
      ),
    );
  }

  void _handleTapNote(
    LocalPostNoteWithHighlights entry,
    List<LocalPostNoteWithHighlights> allEntries,
    bool isMasterDetail, {
    String? initialHighlightId,
  }) {
    final note = entry.note;
    setState(() {
      _selectedNotePostId = note.postId;
      _selectedInitialHighlightId = initialHighlightId;
    });
    if (isMasterDetail) return;

    final siblings =
        allEntries
            .where((e) => e.note.threadId == note.threadId)
            .map((e) => e.note)
            .toList()
          ..sort((a, b) => (a.floor ?? 1 << 20).compareTo(b.floor ?? 1 << 20));
    unawaited(
      showPostNoteSnapshotSheet(
        context: context,
        initialNote: note,
        siblingNotes: siblings,
        initialExpandedHighlightId: initialHighlightId,
        onJumpToLivePost: _jumpToNoteLiveFloor,
        onDeleted: () => _showToast('已移除楼层快照'),
      ),
    );
  }

  Future<void> _openQuickNoteEditor(LocalPostNote note) async {
    await showPostNoteEditorSheet(
      context: context,
      store: ref.read(collectionsStoreProvider),
      note: note,
      showDeleteGuardrail: false,
    );
  }

  Future<void> _jumpToNoteLiveFloor(LocalPostNote note) async {
    // Offline check: if the target page is not cached and we're offline, stay
    // on the preserved snapshot and inform the user gently.
    if (_isOffline) {
      final cached = await ref
          .read(forumRepositoryProvider)
          .loadCachedPostsByIds(note.threadId, <String>[note.postId]);
      if (!cached.containsKey(note.postId)) {
        if (mounted) {
          _showToast('当前离线且原楼所在页未缓存，已保留本机快照供阅读');
        }
        return;
      }
    }
    final intent = ref.read(aiStudioLaunchIntentProvider);
    _openThread(
      note.threadId,
      openAiOnEnter:
          intent?.threadId == note.threadId &&
          intent?.focusedPostId == note.postId &&
          intent?.prefilledQuestion != null,
      locator: ContainingPost(note.postId),
      title: note.threadTitle,
      boardId: note.boardId,
    );
  }

  Widget _buildSkeletonList() {
    return ListView.builder(
      itemCount: 6,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      itemBuilder: (context, _) => const Padding(
        padding: EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            EditorialPulseSkeleton(height: 14, width: 220),
            SizedBox(height: 7),
            EditorialPulseSkeleton(height: 11, width: 150),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyOrCrossTabState({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required bool isFavoritesTab,
    required bool hasQuery,
    required int oppositeMatches,
    required bool offline,
  }) {
    if (hasQuery) {
      final oppositeLabel = isFavoritesTab ? '楼层笔记' : '主题收藏';
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              EditorialEmptyState(
                icon: FLucideIcons.searchX,
                title: '当前栏未找到「${_searchQuery.trim()}」',
                subtitle: oppositeMatches > 0
                    ? '另一栏「$oppositeLabel」中存在 $oppositeMatches 条匹配结果'
                    : '尝试换一个关键词或清空筛选条件',
              ),
              if (oppositeMatches > 0) ...<Widget>[
                const SizedBox(height: 12),
                EditorialButton(
                  key: const Key('collections_cross_tab_jump_btn'),
                  label: '前往「$oppositeLabel」看 $oppositeMatches 条命中 →',
                  variant: EditorialButtonVariant.primary,
                  compact: true,
                  onPressed: () =>
                      setState(() => _activeTab = isFavoritesTab ? 1 : 0),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final hasActiveFilters = isFavoritesTab
        ? (_uncaughtOnly || _selectedFavBoardId != null)
        : (_annotatedOnly ||
              _selectedNoteBoardId != null ||
              _explicitBookmarkOnly ||
              _origin != null ||
              _selectedHighlightColor != null);

    if (isFavoritesTab) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              EditorialEmptyState(
                icon: hasActiveFilters
                    ? FLucideIcons.listFilter
                    : FLucideIcons.bookmark,
                title: hasActiveFilters ? '当前筛选条件下暂无收藏' : '暂无主题收藏',
                subtitle: hasActiveFilters
                    ? '可清空筛选条件查看全部主题收藏'
                    : '在读帖页顶栏轻点书签图标，即可同步收藏至 4D4Y',
              ),
              if (hasActiveFilters) ...<Widget>[
                const SizedBox(height: 12),
                EditorialButton(
                  key: const Key('collections_fav_empty_clear_filter'),
                  label: '清空筛选',
                  variant: EditorialButtonVariant.subtle,
                  compact: true,
                  onPressed: () => setState(() {
                    _uncaughtOnly = false;
                    _selectedFavBoardId = null;
                  }),
                ),
              ] else if (!offline) ...<Widget>[
                const SizedBox(height: 12),
                EditorialButton(
                  label: '从 4D4Y 同步收藏',
                  icon: FLucideIcons.refreshCw,
                  variant: EditorialButtonVariant.subtle,
                  compact: true,
                  onPressed: () => _syncRemoteFavorites(userInitiated: true),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            EditorialEmptyState(
              icon: hasActiveFilters
                  ? FLucideIcons.listFilter
                  : FLucideIcons.bookMarked,
              title: hasActiveFilters ? '当前筛选条件下暂无楼层笔记' : '暂无楼层笔记',
              subtitle: hasActiveFilters
                  ? '可清空筛选条件查看全部本机快照'
                  : '在读帖页任意楼层 #楼号 右侧轻点书签，即可永久留存整楼快照与批注',
            ),
            if (hasActiveFilters) ...<Widget>[
              const SizedBox(height: 12),
              EditorialButton(
                key: const Key('collections_note_empty_clear_filter'),
                label: '清空筛选',
                variant: EditorialButtonVariant.subtle,
                compact: true,
                onPressed: () => setState(() {
                  _annotatedOnly = false;
                  _selectedNoteBoardId = null;
                  _explicitBookmarkOnly = false;
                  _origin = null;
                  _selectedHighlightColor = null;
                }),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _truncate(String s, int maxChars) {
    if (s.runes.length <= maxChars) return s;
    return '${String.fromCharCodes(s.runes.take(maxChars))}…';
  }
}

final class _NoteBookGroup {
  const _NoteBookGroup({
    required this.threadId,
    required this.threadTitle,
    required this.boardName,
    required this.entries,
    required this.annotatedCount,
    required this.totalHighlights,
    required this.colorCounts,
    required this.latestSavedAt,
  });

  final String threadId;
  final String threadTitle;
  final String boardName;
  final List<LocalPostNoteWithHighlights> entries;
  final int annotatedCount;
  final int totalHighlights;
  final Map<HighlightColor, int> colorCounts;
  final DateTime latestSavedAt;
}

/// Recessed independent Folio Card for grouped reading notes ("归册") with
/// a 2.5px 4-color highlight spectrum hairline along the top edge and an
/// unobtrusive `导出 .md` micro-button.
class _FolioBookCard extends StatelessWidget {
  const _FolioBookCard({
    super.key,
    required this.group,
    required this.collapsed,
    required this.isSyncedFavorite,
    required this.onToggle,
    required this.onExportMarkdown,
    required this.rowBuilder,
  });

  final _NoteBookGroup group;
  final bool collapsed;
  final bool isSyncedFavorite;
  final VoidCallback onToggle;
  final VoidCallback onExportMarkdown;
  final Widget Function(LocalPostNoteWithHighlights entry, bool isLast)
  rowBuilder;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    const radius = BorderRadius.all(Radius.circular(10));

    final statsParts = <String>['${group.entries.length} 楼'];
    if (group.totalHighlights > 0) {
      statsParts.add('${group.totalHighlights} 划');
    } else if (group.annotatedCount > 0) {
      statsParts.add('${group.annotatedCount} 批注');
    }
    final statsText = statsParts.join(' · ');

    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: radius,
        border: Border.all(
          color: tokens.isDark ? tokens.borderStrong : tokens.borderSubtle,
        ),
        boxShadow: tokens.isDark
            ? null
            : <BoxShadow>[
                BoxShadow(
                  color: tokens.floatingShadowColor,
                  blurRadius: 10,
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(
          children: <Widget>[
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                // 2.5px four-color proportional highlight spectrum hairline
                if (group.totalHighlights > 0)
                  SizedBox(
                    key: ValueKey<String>(
                      'note_book_spectrum_${group.threadId}',
                    ),
                    height: 2.5,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        for (final color in HighlightColor.values)
                          if ((group.colorCounts[color] ?? 0) > 0)
                            Expanded(
                              flex: group.colorCounts[color]!,
                              child: ColoredBox(
                                color: resolveHighlightBrushColor(
                                  tokens,
                                  color,
                                ),
                              ),
                            ),
                      ],
                    ),
                  ),
                InkWell(
                  key: ValueKey<String>('note_book_header_${group.threadId}'),
                  onTap: onToggle,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
                    decoration: BoxDecoration(
                      color: tokens.bgSubtle,
                      border: collapsed
                          ? null
                          : Border(
                              bottom: BorderSide(color: tokens.borderSubtle),
                            ),
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          FLucideIcons.bookMarked,
                          size: 13.5,
                          color: tokens.accentPrimary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                group.threadTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type.uiLabel.copyWith(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.inkPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Row(
                                children: <Widget>[
                                  if (group.boardName.isNotEmpty) ...<Widget>[
                                    Flexible(
                                      child: Text(
                                        group.boardName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: type.metaMono.copyWith(
                                          fontSize: 10,
                                          color: tokens.inkMuted,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      ' · ',
                                      style: type.metaMono.copyWith(
                                        fontSize: 10,
                                        color: tokens.inkMuted,
                                      ),
                                    ),
                                  ],
                                  Flexible(
                                    flex: 2,
                                    child: Text(
                                      statsText,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: type.metaMono.copyWith(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        color: tokens.inkSecondary,
                                      ),
                                    ),
                                  ),
                                  if (isSyncedFavorite) ...<Widget>[
                                    const SizedBox(width: 6),
                                    Icon(
                                      FLucideIcons.cloud,
                                      size: 10,
                                      color: tokens.inkMuted,
                                    ),
                                    const SizedBox(width: 2),
                                    Text(
                                      '同步',
                                      style: type.metaMono.copyWith(
                                        fontSize: 9.5,
                                        color: tokens.inkMuted,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Tooltip(
                          message: '导出 Markdown',
                          child: InkWell(
                            key: ValueKey<String>(
                              'note_book_export_md_${group.threadId}',
                            ),
                            onTap: onExportMarkdown,
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rXs,
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.bgSurface,
                                borderRadius: BorderRadius.circular(
                                  DejavuThemeTokens.rXs,
                                ),
                                border: Border.all(color: tokens.borderSubtle),
                              ),
                              child: Text(
                                '导出 .md',
                                style: type.metaMono.copyWith(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.inkSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          collapsed
                              ? FLucideIcons.chevronRight
                              : FLucideIcons.chevronDown,
                          size: 14,
                          color: tokens.inkMuted,
                        ),
                      ],
                    ),
                  ),
                ),
                if (!collapsed)
                  for (var i = 0; i < group.entries.length; i++)
                    rowBuilder(group.entries[i], i == group.entries.length - 1),
              ],
            ),
            if (tokens.isDark)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 1,
                child: IgnorePointer(
                  child: ColoredBox(color: tokens.floatingTopHighlight),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// D1 Floor Mother Card supporting all 4 floor states:
/// 1. Explicit bookmark + floor note + highlights (all coexisting cleanly);
/// 2. Sentence highlights only (implicit snapshot -> shows highlight sub-rows without repeating body lead);
/// 3. Whole-floor bookmark + floor note (2-line excerpt + floor note bar);
/// 4. Pure whole-floor bookmark (2-line excerpt).
class _CompactNoteRow extends StatefulWidget {
  const _CompactNoteRow({
    required this.entry,
    required this.showSourceTitle,
    required this.selected,
    required this.highlightQuery,
    required this.onTap,
    required this.onEditNote,
    required this.onJumpLive,
    required this.onDelete,
    this.focusedHighlightColor,
    this.origin,
    this.onTapHighlight,
    this.showBottomBorder = true,
  });

  final LocalPostNoteWithHighlights entry;
  final HighlightColor? focusedHighlightColor;
  final HighlightOrigin? origin;
  final bool showSourceTitle;
  final bool selected;
  final String highlightQuery;
  final VoidCallback onTap;
  final ValueChanged<LocalPostHighlight>? onTapHighlight;
  final VoidCallback onEditNote;
  final VoidCallback onJumpLive;
  final VoidCallback onDelete;
  final bool showBottomBorder;

  @override
  State<_CompactNoteRow> createState() => _CompactNoteRowState();
}

class _CompactNoteRowState extends State<_CompactNoteRow> {
  bool _hovered = false;

  Future<void> _showContextMenu(BuildContext context, Offset globalPos) async {
    final overlay =
        Navigator.of(
              context,
              rootNavigator: true,
            ).overlay?.context.findRenderObject()
            as RenderBox?;
    if (overlay == null) return;
    final choice = await showMenu<String>(
      useRootNavigator: true,
      context: context,
      popUpAnimationStyle: AnimationStyle.noAnimation,
      position: RelativeRect.fromRect(
        overlay.globalToLocal(globalPos) & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: <PopupMenuEntry<String>>[
        PopupMenuItem<String>(
          value: 'edit',
          child: Text(widget.entry.note.hasNote ? '修改批注' : '写一句批注'),
        ),
        const PopupMenuItem<String>(value: 'jump', child: Text('跳回原楼')),
        const PopupMenuItem<String>(value: 'delete', child: Text('移除楼层快照')),
      ],
    );
    switch (choice) {
      case 'edit':
        widget.onEditNote();
      case 'jump':
        widget.onJumpLive();
      case 'delete':
        widget.onDelete();
    }
  }

  Future<void> _showMobileMenu(BuildContext context) async {
    final note = widget.entry.note;
    final floorText = note.floor != null ? '#${note.floor}' : '楼层快照';
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => EditorialSheetContainer(
        title: '$floorText · ${note.authorName}',
        subtitle: note.threadTitle,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ListTile(
                leading: const Icon(FLucideIcons.penLine, size: 18),
                title: Text(note.hasNote ? '修改批注' : '写一句批注'),
                onTap: () {
                  Navigator.pop(ctx);
                  widget.onEditNote();
                },
              ),
              ListTile(
                leading: const Icon(FLucideIcons.arrowUpRight, size: 18),
                title: const Text('跳回原楼'),
                onTap: () {
                  Navigator.pop(ctx);
                  widget.onJumpLive();
                },
              ),
              ListTile(
                leading: Icon(
                  FLucideIcons.trash2,
                  size: 18,
                  color: DejavuThemeTokens.of(context).semanticDanger,
                ),
                title: const Text('移除楼层快照'),
                onTap: () {
                  Navigator.pop(ctx);
                  widget.onDelete();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final isDesktop = DejavuMotion.isDesktopPlatform();
    final note = widget.entry.note;
    final allHighlights = widget.entry.highlights
        .where((h) => widget.origin == null || h.origin == widget.origin)
        .toList();
    final visibleHighlights = widget.focusedHighlightColor == null
        ? allHighlights
        : allHighlights
              .where((h) => h.color == widget.focusedHighlightColor)
              .toList();
    final hasHighlights = visibleHighlights.isNotEmpty;
    final floorText = note.floor != null ? '#${note.floor}' : '#?';
    final excerpt = note.plainText.replaceAll(RegExp(r'\s+'), ' ').trim();
    final hasCover =
        note.coverImageUrl != null && note.coverImageUrl!.isNotEmpty;
    Widget content = AnimatedContainer(
      duration: DejavuMotion.micro(context),
      decoration: BoxDecoration(
        color: widget.selected
            ? tokens.bgActive
            : (_hovered
                  ? tokens.bgSubtle.withValues(alpha: 0.72)
                  : tokens.bgSurface),
        border: Border(
          right: BorderSide(
            color: widget.selected ? tokens.accentPrimary : Colors.transparent,
            width: 2.5,
          ),
          bottom: widget.showBottomBorder
              ? BorderSide(color: tokens.borderSubtle)
              : BorderSide.none,
        ),
      ),
      child: InkWell(
        key: ValueKey<String>('compact_note_row_${note.postId}'),
        onTap: widget.onTap,
        onLongPress: !isDesktop ? () => _showMobileMenu(context) : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 9, 13, 9),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    // Top meta row: `#floor` + author + OP + live status + saved date (wrap-safe at 320dp + 1.5x)
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Wrap(
                            spacing: 5,
                            runSpacing: 3,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: <Widget>[
                              Text(
                                floorText,
                                style: type.metaMono.copyWith(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.accentPrimary,
                                ),
                              ),
                              ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 120,
                                ),
                                child: Text(
                                  note.authorName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: type.uiLabel.copyWith(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: tokens.inkSecondary,
                                  ),
                                ),
                              ),
                              if (note.isOp)
                                _SmallTag(
                                  label: '楼主',
                                  fg: tokens.accentPrimary,
                                  bg: tokens.accentPrimarySoft,
                                  border: tokens.accentPrimaryBorder,
                                ),
                              if (note.liveStatus ==
                                  LocalPostNoteLiveStatus.edited)
                                _SmallTag(
                                  label: '已编',
                                  fg: tokens.semanticWarning,
                                  bg: tokens.semanticWarningSoft,
                                  border: tokens.semanticWarningBorder,
                                )
                              else if (note.liveStatus ==
                                  LocalPostNoteLiveStatus.deleted)
                                _SmallTag(
                                  label: '已删',
                                  fg: tokens.semanticDanger,
                                  bg: tokens.semanticDangerSoft,
                                  border: tokens.semanticDangerBorder,
                                ),
                              if (!hasHighlights)
                                _SmallTag(
                                  label: '整楼快照',
                                  fg: tokens.inkMuted,
                                  bg: tokens.bgSubtle,
                                  border: tokens.borderSubtle,
                                ),
                              Text(
                                _formatCompactSavedDate(note.savedAt),
                                style: type.metaMono.copyWith(
                                  fontSize: 10.5,
                                  color: tokens.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (note.explicitBookmark) ...<Widget>[
                          const SizedBox(width: 6),
                          EditorialBookmarkGlyph(
                            saved: true,
                            hasNote: note.hasNote,
                            size: 11.5,
                            cutoutColor: widget.selected
                                ? tokens.bgActive
                                : tokens.bgSurface,
                          ),
                        ],
                      ],
                    ),

                    if (widget.showSourceTitle) ...<Widget>[
                      const SizedBox(height: 2.5),
                      Row(
                        children: <Widget>[
                          if (note.boardName.isNotEmpty) ...<Widget>[
                            Text(
                              '[${note.boardName}] ',
                              style: type.metaMono.copyWith(
                                fontSize: 10,
                                color: tokens.inkMuted,
                              ),
                            ),
                          ],
                          Expanded(
                            child: Text(
                              note.threadTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: type.uiLabel.copyWith(
                                fontSize: 11,
                                fontWeight: FontWeight.w400,
                                color: tokens.inkMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],

                    if (hasHighlights) ...<Widget>[
                      // State 1 & State 2: Floor-level note (if any) first, then nested colored highlight sub-rows.
                      if (note.hasNote &&
                          widget.origin != HighlightOrigin.ai) ...<Widget>[
                        const SizedBox(height: 5),
                        Container(
                          key: ValueKey<String>(
                            'd1_floor_note_bar_${note.postId}',
                          ),
                          padding: const EdgeInsets.fromLTRB(7, 3, 6, 3),
                          decoration: BoxDecoration(
                            color: tokens.bgSubtle,
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rXs,
                            ),
                            border: Border(
                              left: BorderSide(
                                color: tokens.accentPrimary,
                                width: 2,
                              ),
                            ),
                          ),
                          child: Row(
                            children: <Widget>[
                              Text(
                                '整楼',
                                style: type.metaMono.copyWith(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.accentPrimary,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: _HighlightedText(
                                  text: note.noteText,
                                  query: widget.highlightQuery,
                                  maxLines: 1,
                                  style: type.uiLabel.copyWith(
                                    fontSize: 12,
                                    height: 1.3,
                                    fontWeight: FontWeight.w500,
                                    color: tokens.inkPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      for (final hl in visibleHighlights) ...<Widget>[
                        const SizedBox(height: 5),
                        InkWell(
                          key: ValueKey<String>('d1_highlight_subrow_${hl.id}'),
                          onTap: () => widget.onTapHighlight != null
                              ? widget.onTapHighlight!(hl)
                              : widget.onTap(),
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rXs,
                          ),
                          child: CustomPaint(
                            foregroundPainter: hl.isAi
                                ? AiHighlightRule(tokens.accentAi)
                                : null,
                            child: Container(
                              padding: const EdgeInsets.fromLTRB(8, 4, 6, 4),
                              decoration: BoxDecoration(
                                color: resolveHighlightWashColor(
                                  tokens,
                                  hl.color,
                                ),
                                borderRadius: BorderRadius.circular(
                                  DejavuThemeTokens.rXs,
                                ),
                                border: hl.isAi
                                    ? null
                                    : Border(
                                        left: BorderSide(
                                          color: resolveHighlightBrushColor(
                                            tokens,
                                            hl.color,
                                          ),
                                          width: 2.5,
                                        ),
                                      ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  if (hl.isAi) const AiHighlightLabel(),
                                  _HighlightedText(
                                    text: hl.exactText
                                        .replaceAll(RegExp(r'\s+'), ' ')
                                        .trim(),
                                    query: widget.highlightQuery,
                                    maxLines: 2,
                                    style: type.readingBody.copyWith(
                                      fontFamily: DejavuFonts.serif,
                                      fontFamilyFallback:
                                          DejavuFonts.serifFallback,
                                      fontSize: 12.5,
                                      height: 1.42,
                                      fontWeight: FontWeight.w400,
                                      color: tokens.inkPrimary,
                                    ),
                                  ),
                                  if (hl.hasNote) ...<Widget>[
                                    const SizedBox(height: 2.5),
                                    _HighlightedText(
                                      text: hl.noteText
                                          .replaceAll(RegExp(r'\s+'), ' ')
                                          .trim(),
                                      query: widget.highlightQuery,
                                      maxLines: 1,
                                      style: type.uiLabel.copyWith(
                                        fontSize: 11.5,
                                        height: 1.32,
                                        fontWeight: FontWeight.w400,
                                        color: hl.isAi
                                            ? tokens.inkSecondary
                                            : tokens.inkMuted,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ] else ...<Widget>[
                      // State 3 & State 4: Pure whole-floor bookmark (with or without floor note).
                      const SizedBox(height: 4),
                      _HighlightedText(
                        text: excerpt.isEmpty ? '（无纯文本正文）' : excerpt,
                        query: widget.highlightQuery,
                        maxLines: 2,
                        style: type.uiLabel.copyWith(
                          fontSize: 13,
                          height: 1.42,
                          fontWeight: FontWeight.w400,
                          color: tokens.inkPrimary,
                        ),
                      ),
                      if (note.hasNote) ...<Widget>[
                        const SizedBox(height: 5),
                        Container(
                          padding: const EdgeInsets.fromLTRB(7, 3, 6, 3),
                          decoration: BoxDecoration(
                            color: tokens.bgSubtle,
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rXs,
                            ),
                            border: Border(
                              left: BorderSide(
                                color: tokens.accentPrimary,
                                width: 2,
                              ),
                            ),
                          ),
                          child: Row(
                            children: <Widget>[
                              Icon(
                                FLucideIcons.penLine,
                                size: 10.5,
                                color: tokens.accentPrimary,
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: _HighlightedText(
                                  text: note.noteText,
                                  query: widget.highlightQuery,
                                  maxLines: 1,
                                  style: type.uiLabel.copyWith(
                                    fontSize: 12,
                                    height: 1.3,
                                    fontWeight: FontWeight.w500,
                                    color: tokens.inkPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),

              // Right-hand 42×42 thumbnail tile ONLY when post has images
              if (hasCover) ...<Widget>[
                const SizedBox(width: 10),
                _NoteThumbnailTile(
                  url: note.coverImageUrl!,
                  imageCount: note.imageCount,
                ),
              ],
            ],
          ),
        ),
      ),
    );

    if (isDesktop) {
      content = MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onSecondaryTapDown: (d) =>
              _showContextMenu(context, d.globalPosition),
          child: content,
        ),
      );
    } else {
      content = SwipeActionTile(
        startAction: SwipeActionConfig(
          icon: FLucideIcons.penLine,
          label: note.hasNote ? '改批注' : '写批注',
          accentColor: tokens.accentPrimary,
          onTriggered: widget.onEditNote,
        ),
        endAction: SwipeActionConfig(
          icon: FLucideIcons.trash2,
          label: '移除',
          accentColor: tokens.semanticDanger,
          onTriggered: widget.onDelete,
        ),
        child: content,
      );
    }

    return content;
  }

  static String _formatCompactSavedDate(DateTime dt) {
    final l = dt.toLocal();
    final now = DateTime.now();
    String p2(int n) => n.toString().padLeft(2, '0');
    if (l.year == now.year && l.month == now.month && l.day == now.day) {
      return '${p2(l.hour)}:${p2(l.minute)}';
    }
    if (l.year == now.year) {
      return '${p2(l.month)}-${p2(l.day)}';
    }
    return '${(l.year % 100).toString().padLeft(2, '0')}/${p2(l.month)}';
  }
}

class _NoteThumbnailTile extends StatelessWidget {
  const _NoteThumbnailTile({required this.url, required this.imageCount});

  final String url;
  final int imageCount;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    Widget img = ExtendedImage.network(
      url,
      width: 42,
      height: 42,
      fit: BoxFit.cover,
      cache: true,
      loadStateChanged: (state) {
        if (state.extendedImageLoadState == LoadState.failed) {
          return ColoredBox(
            color: tokens.bgSubtle,
            child: Center(
              child: Icon(FLucideIcons.image, size: 14, color: tokens.inkMuted),
            ),
          );
        }
        return null;
      },
    );

    if (tokens.isDark) {
      img = ColorFiltered(
        colorFilter: DejavuThemeTokens.darkPhotoFilter,
        child: img,
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
      child: SizedBox(
        width: 42,
        height: 42,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            img,
            if (imageCount > 1)
              Positioned(
                right: 2,
                bottom: 2,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 3.5,
                    vertical: 0.5,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.photoOverlayBackground,
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: Text(
                    '$imageCount',
                    style: type.metaMono.copyWith(
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      color: tokens.photoOverlayInk,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _HighlightedText extends StatelessWidget {
  const _HighlightedText({
    required this.text,
    required this.query,
    required this.maxLines,
    required this.style,
  });

  final String text;
  final String query;
  final int maxLines;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final terms = query
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    if (terms.isEmpty) {
      return Text(
        text,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    final tokens = DejavuThemeTokens.of(context);
    final lower = text.toLowerCase();
    final spans = <TextSpan>[];
    var cursor = 0;

    while (cursor < text.length) {
      var bestIdx = -1;
      var bestLen = 0;
      for (final term in terms) {
        final idx = lower.indexOf(term, cursor);
        if (idx >= 0 && (bestIdx < 0 || idx < bestIdx)) {
          bestIdx = idx;
          bestLen = term.length;
        }
      }
      if (bestIdx < 0) {
        spans.add(TextSpan(text: text.substring(cursor)));
        break;
      }
      if (bestIdx > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, bestIdx)));
      }
      spans.add(
        TextSpan(
          text: text.substring(bestIdx, bestIdx + bestLen),
          style: TextStyle(
            backgroundColor: tokens.accentPrimarySoft,
            color: tokens.inkPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
      cursor = bestIdx + bestLen;
    }

    return Text.rich(
      TextSpan(style: style, children: spans),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class _SmallTag extends StatelessWidget {
  const _SmallTag({
    required this.label,
    required this.fg,
    required this.bg,
    required this.border,
  });

  final String label;
  final Color fg;
  final Color bg;
  final Color border;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
        border: Border.all(color: border),
      ),
      child: Text(
        label,
        style: DejavuTypography.of(context).metaMono.copyWith(
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}

class _CollectionsToastPill extends StatelessWidget {
  const _CollectionsToastPill({
    super.key,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final bg = tokens.isDark ? tokens.bgActive : tokens.inkPrimary;
    final fg = tokens.isDark ? tokens.inkPrimary : tokens.bgSurface;

    return Container(
      constraints: const BoxConstraints(maxWidth: 460),
      padding: const EdgeInsets.fromLTRB(14, 9, 10, 9),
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
          if (actionLabel != null && onAction != null) ...<Widget>[
            const SizedBox(width: 10),
            GestureDetector(
              onTap: onAction,
              child: Text(
                actionLabel!,
                style: type.uiLabel.copyWith(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: tokens.accentPrimary,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Ultra-slim "Type × 4 Pure Colors" quick-filter rail directly below the
/// Notes toolbar (`全部` · `🔖 整楼 N` | `● N` `● N` `● N` `● N`).
class _NotesColorQuickFilterRail extends StatelessWidget {
  const _NotesColorQuickFilterRail({
    required this.counts,
    required this.explicitBookmarkOnly,
    required this.selectedColor,
    required this.origin,
    required this.onOrigin,
    required this.onSelectAll,
    required this.onSelectExplicitOnly,
    required this.onSelectColor,
  });

  final NoteHighlightRailCounts counts;
  final bool explicitBookmarkOnly;
  final HighlightColor? selectedColor;
  final HighlightOrigin? origin;
  final ValueChanged<HighlightOrigin> onOrigin;
  final VoidCallback onSelectAll;
  final VoidCallback onSelectExplicitOnly;
  final ValueChanged<HighlightColor> onSelectColor;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final isAll =
        !explicitBookmarkOnly && selectedColor == null && origin == null;

    return Container(
      key: const Key('collections_notes_quick_filter_rail'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: tokens.bgCanvas,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Wrap(
        runSpacing: 6,
        spacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          _RailPill(
            key: const Key('notes_rail_all'),
            selected: isAll,
            onTap: onSelectAll,
            child: Text(
              '全部',
              style: type.uiLabel.copyWith(
                fontSize: 11.5,
                fontWeight: isAll ? FontWeight.w600 : FontWeight.w500,
                color: isAll ? tokens.accentPrimary : tokens.inkSecondary,
              ),
            ),
          ),
          for (final source in HighlightOrigin.values) ...[
            _RailPill(
              key: Key('notes_rail_origin_${source.key}'),
              selected: origin == source,
              onTap: () => onOrigin(source),
              accentOverride: source == HighlightOrigin.ai
                  ? tokens.accentAi
                  : null,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (source == HighlightOrigin.ai) ...[
                    Icon(
                      FLucideIcons.sparkles,
                      size: 11,
                      color: tokens.accentAi,
                    ),
                    const SizedBox(width: 4),
                  ],
                  Text(
                    source == HighlightOrigin.ai ? 'AI' : '手写',
                    style: type.uiLabel.copyWith(
                      fontSize: 11.5,
                      color: source == HighlightOrigin.ai
                          ? tokens.accentAi
                          : origin == source
                          ? tokens.accentPrimary
                          : tokens.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
          _RailPill(
            key: const Key('notes_rail_explicit'),
            selected: explicitBookmarkOnly,
            onTap: onSelectExplicitOnly,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                EditorialBookmarkGlyph(
                  saved: true,
                  size: 10,
                  cutoutColor: explicitBookmarkOnly
                      ? tokens.accentPrimarySoft
                      : tokens.bgSurface,
                ),
                const SizedBox(width: 4),
                Text(
                  '整楼',
                  style: type.uiLabel.copyWith(
                    fontSize: 11.5,
                    fontWeight: explicitBookmarkOnly
                        ? FontWeight.w600
                        : FontWeight.w500,
                    color: explicitBookmarkOnly
                        ? tokens.accentPrimary
                        : tokens.inkSecondary,
                  ),
                ),
                const SizedBox(width: 3),
                Text(
                  '${counts.explicitBookmarkFloors}',
                  style: type.metaMono.copyWith(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: explicitBookmarkOnly
                        ? tokens.accentPrimary
                        : tokens.inkMuted,
                  ),
                ),
              ],
            ),
          ),
          Wrap(
            spacing: 5,
            children: [
              for (final color in HighlightColor.values) ...<Widget>[
                Tooltip(
                  message: resolveHighlightTraditionalName(tokens, color),
                  child: _RailPill(
                    key: Key('notes_rail_color_${color.key}'),
                    selected: selectedColor == color,
                    accentOverride: resolveHighlightBrushColor(tokens, color),
                    onTap: () => onSelectColor(color),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: resolveHighlightBrushColor(tokens, color),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${counts.countForColor(color)}',
                          style: type.metaMono.copyWith(
                            fontSize: 10.5,
                            fontWeight: selectedColor == color
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: selectedColor == color
                                ? tokens.inkPrimary
                                : tokens.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _RailPill extends StatelessWidget {
  const _RailPill({
    super.key,
    required this.selected,
    required this.onTap,
    required this.child,
    this.accentOverride,
  });

  final bool selected;
  final VoidCallback onTap;
  final Widget child;
  final Color? accentOverride;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final accent = accentOverride ?? tokens.accentPrimary;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: tokens.isDark ? 0.20 : 0.12)
              : tokens.bgSurface,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
          border: Border.all(
            color: selected
                ? accent.withValues(alpha: tokens.isDark ? 0.45 : 0.38)
                : tokens.borderSubtle,
          ),
        ),
        child: child,
      ),
    );
  }
}
