import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/providers.dart';
import '../feed/feed_row.dart';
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
    this.onOpenThread,
    this.embeddedInDesktopWorkbench = false,
  });

  final VoidCallback? onBack;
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

  // Tab 0 filters
  bool _uncaughtOnly = false;
  String? _selectedBoardId;

  // Tab 1 filters & view mode
  bool _annotatedOnly = false;
  _NoteViewMode _noteViewMode = _NoteViewMode.grouped;
  final Set<String> _collapsedThreadIds = <String>{};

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

  // Cached Drift stream subscriptions (avoid StreamBuilder widget rebuild hangs
  // and keep the latest values synchronous for J/K & cross-tab counts).
  CollectionsStore? _streamStore;
  String? _favStreamKey;
  StreamSubscription<List<EnrichedFavoriteThread>>? _favSub;
  bool _favLoaded = false;
  String? _noteStreamKey;
  StreamSubscription<List<LocalPostNote>>? _noteSub;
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
  List<LocalPostNote> _latestNotes = const <LocalPostNote>[];

  void _ensureStreams(CollectionsStore store) {
    final favKey = '$_searchQuery|${_selectedBoardId ?? ''}|$_uncaughtOnly';
    if (!identical(_streamStore, store) || _favStreamKey != favKey) {
      _favStreamKey = favKey;
      unawaited(_favSub?.cancel());
      _favSub = store
          .watchFavoriteThreads(
            search: _searchQuery,
            boardId: _selectedBoardId,
            uncaughtOnly: _uncaughtOnly,
          )
          .listen((items) {
            if (!mounted) return;
            setState(() {
              _latestFavorites = items;
              _favLoaded = true;
            });
          });
    }
    final noteKey = '$_searchQuery|$_annotatedOnly';
    if (!identical(_streamStore, store) || _noteStreamKey != noteKey) {
      _noteStreamKey = noteKey;
      unawaited(_noteSub?.cancel());
      _noteSub = store
          .watchPostNotes(search: _searchQuery, annotatedOnly: _annotatedOnly)
          .listen((items) {
            if (!mounted) return;
            setState(() {
              _latestNotes = items;
              _noteLoaded = true;
            });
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
    _favScrollCtrl
      ..removeListener(_onFavScroll)
      ..dispose();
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
    _keyboardHandle.movePrevious = () => _stepSelection(-1);
  }

  void _unregisterKeyboardHandle() {
    if (_keyboardHandle.handleEscape == _handleEscape) {
      _keyboardHandle.handleEscape = null;
      _keyboardHandle.moveNext = null;
      _keyboardHandle.movePrevious = null;
    }
  }

  bool _handleEscape() {
    if (_detailPaneKey.currentState?.cancelEditingIfActive() == true) {
      return true;
    }
    if (_searchFocus.hasFocus) {
      _searchFocus.unfocus();
      return true;
    }
    if (_searchQuery.isNotEmpty) {
      _clearSearch();
      return true;
    }
    if (widget.onBack != null) {
      widget.onBack!();
      return true;
    }
    return false;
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
      final curIdx = ordered.indexWhere((n) => n.postId == _selectedNotePostId);
      final nextIdx = curIdx < 0
          ? 0
          : (curIdx + delta).clamp(0, ordered.length - 1);
      setState(() => _selectedNotePostId = ordered[nextIdx].postId);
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
    if (intent.focusThreadId != null) {
      _noteViewMode = _NoteViewMode.grouped;
      _collapsedThreadIds.remove(intent.focusThreadId);
    }
    if (intent.focusPostId != null) {
      _selectedNotePostId = intent.focusPostId;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(collectionsLaunchIntentProvider.notifier).set(null);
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
  }) {
    final selection = ThreadSelection(
      threadId: threadId,
      locator: locator,
      initialTitle: title,
      boardId: boardId,
      authorName: authorName,
      replyCount: replyCount,
      openReplies: openReplies,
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

  Future<void> _deleteNoteWithUndo(LocalPostNote note) async {
    final store = ref.read(collectionsStoreProvider);
    final removed = await store.deletePostNote(note.postId);
    if (!mounted || removed == null) return;
    if (_selectedNotePostId == note.postId) {
      setState(() => _selectedNotePostId = null);
    }
    final floorText = note.floor != null ? '#${note.floor}' : '该楼';
    _showToast(
      '已移除 $floorText 快照',
      onUndo: () {
        unawaited(store.restorePostNote(removed));
      },
    );
  }

  void _jumpFromFavoriteNoteBadge(String threadId) {
    setState(() {
      _activeTab = 1;
      _noteViewMode = _NoteViewMode.grouped;
      _collapsedThreadIds.remove(threadId);
    });
    final match = _latestNotes.where((n) => n.threadId == threadId).firstOrNull;
    if (match != null) {
      setState(() => _selectedNotePostId = match.postId);
    }
  }

  List<LocalPostNote> _orderedNotesForDisplay(List<LocalPostNote> notes) {
    if (_noteViewMode == _NoteViewMode.timeline) return notes;
    final grouped = _groupNotesByThread(notes);
    return <LocalPostNote>[
      for (final book in grouped)
        if (!_collapsedThreadIds.contains(book.threadId)) ...book.notes,
    ];
  }

  List<_NoteBookGroup> _groupNotesByThread(List<LocalPostNote> notes) {
    final byThread = <String, List<LocalPostNote>>{};
    for (final note in notes) {
      (byThread[note.threadId] ??= <LocalPostNote>[]).add(note);
    }
    final groups = <_NoteBookGroup>[];
    for (final entry in byThread.entries) {
      final list = List<LocalPostNote>.of(entry.value)
        ..sort((a, b) {
          final fa = a.floor ?? 1 << 20;
          final fb = b.floor ?? 1 << 20;
          if (fa != fb) return fa.compareTo(fb);
          return a.savedAt.compareTo(b.savedAt);
        });
      final latestSaved = list.fold<DateTime>(
        list.first.savedAt,
        (best, item) => item.savedAt.isAfter(best) ? item.savedAt : best,
      );
      final annotatedCount = list.where((n) => n.hasNote).length;
      final first = list.first;
      groups.add(
        _NoteBookGroup(
          threadId: entry.key,
          threadTitle: first.threadTitle.isNotEmpty
              ? first.threadTitle
              : '主题 #${entry.key}',
          boardName: first.boardName,
          notes: list,
          annotatedCount: annotatedCount,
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
          if (pendingIntent.focusThreadId != null) {
            _noteViewMode = _NoteViewMode.grouped;
            _collapsedThreadIds.remove(pendingIntent.focusThreadId);
          }
          if (pendingIntent.focusPostId != null) {
            _selectedNotePostId = pendingIntent.focusPostId;
          }
        });
        ref.read(collectionsLaunchIntentProvider.notifier).set(null);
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
                  _buildSearchBar(tokens, type),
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
          if (widget.onBack != null) ...<Widget>[
            IconButton(
              key: const Key('collections_back_btn'),
              tooltip: '返回',
              onPressed: widget.onBack,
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
        ],
      ),
    );
  }

  Widget _buildSearchBar(DejavuThemeTokens tokens, DejavuTypography type) {
    return Container(
      color: tokens.bgSurface,
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: TextField(
        key: const Key('collections_search_field'),
        controller: _searchCtrl,
        focusNode: _searchFocus,
        onChanged: (value) => setState(() => _searchQuery = value),
        style: type.uiLabel.copyWith(fontSize: 13.5, color: tokens.inkPrimary),
        decoration: InputDecoration(
          isDense: true,
          hintText: '搜索标题、作者、版块、正文摘录、批注或 #楼号…',
          hintStyle: type.uiLabel.copyWith(
            fontSize: 12.5,
            fontWeight: FontWeight.w400,
            color: tokens.inkMuted,
          ),
          prefixIcon: Icon(
            FLucideIcons.search,
            size: 15,
            color: tokens.inkMuted,
          ),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  key: const Key('collections_search_clear'),
                  tooltip: '清空搜索',
                  onPressed: _clearSearch,
                  icon: Icon(FLucideIcons.x, size: 14, color: tokens.inkMuted),
                  visualDensity: VisualDensity.compact,
                )
              : null,
          filled: true,
          fillColor: tokens.bgSubtle,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 8,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            borderSide: BorderSide(color: tokens.borderSubtle),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            borderSide: BorderSide(color: tokens.borderSubtle),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            borderSide: BorderSide(color: tokens.borderStrong),
          ),
        ),
      ),
    );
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

      return Expanded(
        child: InkWell(
          key: Key(
            index == 0 ? 'collections_tab_favorites' : 'collections_tab_notes',
          ),
          onTap: () {
            _searchFocus.unfocus();
            setState(() => _activeTab = index);
          },
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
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
                          fontSize: 13.5,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: selected
                              ? tokens.inkPrimary
                              : tokens.inkSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      key: Key(
                        index == 0
                            ? 'collections_tab_fav_count'
                            : 'collections_tab_note_count',
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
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
                          fontSize: 10.5,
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
                    Icon(subIcon, size: 10.5, color: tokens.inkMuted),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.metaMono.copyWith(
                          fontSize: 10,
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

    // Dynamic board pills derived from catalog roots + boards appearing in favorites.
    final boardOptions = <({String id, String name})>[];
    final seenBoards = <String>{};
    for (final root in catalog.roots) {
      if (seenBoards.add(root.id)) {
        boardOptions.add((id: root.id, name: root.name));
      }
    }
    for (final fav in _latestFavorites) {
      if (fav.boardId.isNotEmpty && seenBoards.add(fav.boardId)) {
        boardOptions.add((
          id: fav.boardId,
          name: fav.boardName.isNotEmpty ? fav.boardName : '#${fav.boardId}',
        ));
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Filter chip bar (`未追平` + board pills)
        Container(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
          decoration: BoxDecoration(
            color: tokens.bgCanvas,
            border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                _FilterPill(
                  key: const Key('collections_fav_filter_uncaught'),
                  label: '未追平',
                  selected: _uncaughtOnly,
                  onTap: () => setState(() => _uncaughtOnly = !_uncaughtOnly),
                ),
                const SizedBox(width: 6),
                _FilterPill(
                  label: '全部',
                  selected: _selectedBoardId == null,
                  onTap: () => setState(() => _selectedBoardId = null),
                ),
                for (final b in boardOptions) ...<Widget>[
                  const SizedBox(width: 6),
                  _FilterPill(
                    label: b.name,
                    selected: _selectedBoardId == b.id,
                    onTap: () => setState(
                      () => _selectedBoardId = _selectedBoardId == b.id
                          ? null
                          : b.id,
                    ),
                  ),
                ],
              ],
            ),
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
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Tab 1: 楼层笔记 (Local Permanent Snapshots + L1 Notes)
  // ---------------------------------------------------------------------------

  Widget _buildNotesTab({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required List<LocalPostNote> notes,
    required bool loading,
    required Set<String> favIds,
    required int oppositeMatches,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMasterDetail = constraints.maxWidth >= 700;
        final ordered = _orderedNotesForDisplay(notes);

        // Keep desktop right-hand reading desk synced to a valid selection.
        LocalPostNote? selectedNote;
        if (isMasterDetail && ordered.isNotEmpty) {
          selectedNote =
              ordered
                  .where((n) => n.postId == _selectedNotePostId)
                  .firstOrNull ??
              ordered.first;
        }

        final listColumn = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // Minimal L1 filter strip: left `全部 / 有批注`, right `归册 / 时间`
            Container(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
              decoration: BoxDecoration(
                color: tokens.bgCanvas,
                border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
              ),
              child: Row(
                children: <Widget>[
                  _FilterPill(
                    key: const Key('collections_note_filter_all'),
                    label: '全部',
                    selected: !_annotatedOnly,
                    onTap: () => setState(() => _annotatedOnly = false),
                  ),
                  const SizedBox(width: 6),
                  _FilterPill(
                    key: const Key('collections_note_filter_annotated'),
                    label: '有批注',
                    selected: _annotatedOnly,
                    onTap: () => setState(() => _annotatedOnly = true),
                  ),
                  const Spacer(),
                  _MiniModeSwitcher(
                    mode: _noteViewMode,
                    onChanged: (next) => setState(() => _noteViewMode = next),
                  ),
                ],
              ),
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
            : (notes.where((n) => n.threadId == selectedNote!.threadId).toList()
                ..sort(
                  (a, b) => (a.floor ?? 1 << 20).compareTo(b.floor ?? 1 << 20),
                ));
        final selectedIdx = selectedNote == null
            ? -1
            : ordered.indexWhere((n) => n.postId == selectedNote!.postId);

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
                      onSelectSibling: (sib) =>
                          setState(() => _selectedNotePostId = sib.postId),
                      onPreviousItem: selectedIdx > 0
                          ? () => setState(
                              () => _selectedNotePostId =
                                  ordered[selectedIdx - 1].postId,
                            )
                          : null,
                      onNextItem:
                          selectedIdx >= 0 && selectedIdx < ordered.length - 1
                          ? () => setState(
                              () => _selectedNotePostId =
                                  ordered[selectedIdx + 1].postId,
                            )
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
    required List<LocalPostNote> notes,
    required Set<String> favIds,
    required bool isMasterDetail,
    required String? selectedPostId,
  }) {
    if (_noteViewMode == _NoteViewMode.timeline) {
      return ListView.builder(
        itemCount: notes.length,
        itemBuilder: (context, index) {
          final note = notes[index];
          return _CompactNoteRow(
            note: note,
            showSourceTitle: true,
            selected: isMasterDetail && note.postId == selectedPostId,
            highlightQuery: _searchQuery,
            onTap: () => _handleTapNote(note, notes, isMasterDetail),
            onEditNote: () => _openQuickNoteEditor(note),
            onJumpLive: () => _jumpToNoteLiveFloor(note),
            onDelete: () => _deleteNoteWithUndo(note),
          );
        },
      );
    }

    // Grouped by thread ("归册") with full-width recessed book header bands
    final groups = _groupNotesByThread(notes);
    final entries = <Object>[];
    for (final group in groups) {
      entries.add(group);
      if (!_collapsedThreadIds.contains(group.threadId)) {
        entries.addAll(group.notes);
      }
    }

    return ListView.builder(
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final item = entries[index];
        if (item is _NoteBookGroup) {
          final collapsed = _collapsedThreadIds.contains(item.threadId);
          return _BookHeaderBand(
            key: ValueKey<String>('note_book_header_${item.threadId}'),
            group: item,
            collapsed: collapsed,
            isSyncedFavorite: favIds.contains(item.threadId),
            isFirst: index == 0,
            onToggle: () => setState(() {
              if (collapsed) {
                _collapsedThreadIds.remove(item.threadId);
              } else {
                _collapsedThreadIds.add(item.threadId);
              }
            }),
          );
        }
        final note = item as LocalPostNote;
        final nextIsHeader =
            index + 1 < entries.length && entries[index + 1] is _NoteBookGroup;
        return _CompactNoteRow(
          note: note,
          showSourceTitle: false,
          showBottomBorder: !nextIsHeader,
          selected: isMasterDetail && note.postId == selectedPostId,
          highlightQuery: _searchQuery,
          onTap: () => _handleTapNote(note, notes, isMasterDetail),
          onEditNote: () => _openQuickNoteEditor(note),
          onJumpLive: () => _jumpToNoteLiveFloor(note),
          onDelete: () => _deleteNoteWithUndo(note),
        );
      },
    );
  }

  void _handleTapNote(
    LocalPostNote note,
    List<LocalPostNote> allNotes,
    bool isMasterDetail,
  ) {
    setState(() => _selectedNotePostId = note.postId);
    if (isMasterDetail) return;

    final siblings = allNotes.where((n) => n.threadId == note.threadId).toList()
      ..sort((a, b) => (a.floor ?? 1 << 20).compareTo(b.floor ?? 1 << 20));
    unawaited(
      showPostNoteSnapshotSheet(
        context: context,
        initialNote: note,
        siblingNotes: siblings,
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
    _openThread(
      note.threadId,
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

    if (isFavoritesTab) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const EditorialEmptyState(
                icon: FLucideIcons.bookmark,
                title: '暂无主题收藏',
                subtitle: '在读帖页顶栏轻点书签图标，即可同步收藏至 4D4Y',
              ),
              if (!offline) ...<Widget>[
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

    return const EditorialEmptyState(
      icon: FLucideIcons.bookMarked,
      title: '暂无楼层笔记',
      subtitle: '在读帖页任意楼层 #楼号 右侧轻点书签，即可永久留存整楼快照与批注',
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
    required this.notes,
    required this.annotatedCount,
    required this.latestSavedAt,
  });

  final String threadId;
  final String threadTitle;
  final String boardName;
  final List<LocalPostNote> notes;
  final int annotatedCount;
  final DateTime latestSavedAt;
}

/// Recessed editorial book header band mirroring `_FeedDateDivider` aesthetic.
class _BookHeaderBand extends StatelessWidget {
  const _BookHeaderBand({
    super.key,
    required this.group,
    required this.collapsed,
    required this.isSyncedFavorite,
    required this.isFirst,
    required this.onToggle,
  });

  final _NoteBookGroup group;
  final bool collapsed;
  final bool isSyncedFavorite;
  final bool isFirst;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final bg = tokens.isDark
        ? Color.lerp(tokens.bgSubtle, tokens.bgActive, 0.45)!
        : tokens.bgSubtle.withValues(alpha: 0.65);

    final statsText = group.annotatedCount > 0
        ? '${group.notes.length} 楼 · ${group.annotatedCount} 批注'
        : '${group.notes.length} 楼';

    return InkWell(
      onTap: onToggle,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 7, 13, 7),
        decoration: BoxDecoration(
          color: bg,
          border: Border(
            top: isFirst
                ? BorderSide.none
                : BorderSide(color: tokens.borderStrong),
            bottom: BorderSide(color: tokens.borderSubtle),
          ),
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 2.5,
              height: 13,
              decoration: BoxDecoration(
                color: tokens.accentPrimary,
                borderRadius: BorderRadius.circular(1),
              ),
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
                      fontWeight: FontWeight.w600,
                      color: tokens.inkPrimary,
                    ),
                  ),
                  const SizedBox(height: 1.5),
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
                      Text(
                        statsText,
                        style: type.metaMono.copyWith(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: tokens.inkSecondary,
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
            Icon(
              collapsed ? FLucideIcons.chevronRight : FLucideIcons.chevronDown,
              size: 14,
              color: tokens.inkMuted,
            ),
          ],
        ),
      ),
    );
  }
}

/// High-density unified compact note row (6–7 rows scannable per mobile screen).
class _CompactNoteRow extends StatefulWidget {
  const _CompactNoteRow({
    required this.note,
    required this.showSourceTitle,
    required this.selected,
    required this.highlightQuery,
    required this.onTap,
    required this.onEditNote,
    required this.onJumpLive,
    required this.onDelete,
    this.showBottomBorder = true,
  });

  final LocalPostNote note;
  final bool showSourceTitle;
  final bool selected;
  final String highlightQuery;
  final VoidCallback onTap;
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
          child: Text(widget.note.hasNote ? '修改批注' : '写一句批注'),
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
    final floorText = widget.note.floor != null
        ? '#${widget.note.floor}'
        : '楼层快照';
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => EditorialSheetContainer(
        title: '$floorText · ${widget.note.authorName}',
        subtitle: widget.note.threadTitle,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ListTile(
                leading: const Icon(FLucideIcons.penLine, size: 18),
                title: Text(widget.note.hasNote ? '修改批注' : '写一句批注'),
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
    final note = widget.note;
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
                    // Top meta row: `#floor` + author + OP + live status + saved date
                    Row(
                      children: <Widget>[
                        Text(
                          floorText,
                          style: type.metaMono.copyWith(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: tokens.accentPrimary,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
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
                        if (note.isOp) ...<Widget>[
                          const SizedBox(width: 5),
                          _SmallTag(
                            label: '楼主',
                            fg: tokens.accentPrimary,
                            bg: tokens.accentPrimarySoft,
                            border: tokens.accentPrimaryBorder,
                          ),
                        ],
                        if (note.liveStatus ==
                            LocalPostNoteLiveStatus.edited) ...<Widget>[
                          const SizedBox(width: 5),
                          _SmallTag(
                            label: '已编',
                            fg: tokens.semanticWarning,
                            bg: tokens.semanticWarningSoft,
                            border: tokens.semanticWarningBorder,
                          ),
                        ] else if (note.liveStatus ==
                            LocalPostNoteLiveStatus.deleted) ...<Widget>[
                          const SizedBox(width: 5),
                          _SmallTag(
                            label: '已删',
                            fg: tokens.semanticDanger,
                            bg: tokens.semanticDangerSoft,
                            border: tokens.semanticDangerBorder,
                          ),
                        ],
                        const SizedBox(width: 6),
                        Text(
                          _formatCompactSavedDate(note.savedAt),
                          style: type.metaMono.copyWith(
                            fontSize: 10.5,
                            color: tokens.inkMuted,
                          ),
                        ),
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

                    // Body excerpt (max 2 lines) with soft query highlight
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

                    // Optional 1-line vermilion annotation preview (0 extra height when empty)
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

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
        decoration: BoxDecoration(
          color: selected ? tokens.accentPrimarySoft : tokens.bgSurface,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
          border: Border.all(
            color: selected ? tokens.accentPrimaryBorder : tokens.borderSubtle,
          ),
        ),
        child: Text(
          label,
          style: type.uiLabel.copyWith(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? tokens.accentPrimary : tokens.inkSecondary,
          ),
        ),
      ),
    );
  }
}

class _MiniModeSwitcher extends StatelessWidget {
  const _MiniModeSwitcher({required this.mode, required this.onChanged});

  final _NoteViewMode mode;
  final ValueChanged<_NoteViewMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    Widget item(_NoteViewMode target, String label, Key key) {
      final active = mode == target;
      return GestureDetector(
        key: key,
        onTap: () => onChanged(target),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
          decoration: BoxDecoration(
            color: active ? tokens.bgSurface : Colors.transparent,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
          ),
          child: Text(
            label,
            style: type.uiLabel.copyWith(
              fontSize: 11.5,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
              color: active ? tokens.inkPrimary : tokens.inkMuted,
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: tokens.bgSubtle,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          item(
            _NoteViewMode.grouped,
            '归册',
            const Key('collections_note_mode_grouped'),
          ),
          item(
            _NoteViewMode.timeline,
            '时间',
            const Key('collections_note_mode_timeline'),
          ),
        ],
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
