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
import '../collections/archive_toolbar_widgets.dart';
import '../compose/editorial_composer.dart';
import '../feed/feed_row.dart';
import '../search/contextual_find_bar.dart';

enum _DraftSort { recentUpdated, createdTime }

/// Local footprint & drafts archive ("足迹") aligned with Collections ("收藏")
/// visual language:
/// - Dual honest tabs: `阅读足迹` (`⏱ 本地记录`) & `本地草稿` (`✎ 永不淘汰`)
/// - 0ms instant cross-tab search with opposite-tab badge highlights
/// - Both tabs reuse the exact same symmetrical dual-control toolbar
///   (`EditorialToolbarDropdownButton` + `EditorialArchiveFilterMenuBody` +
///   `EditorialDualSegmentToggle`).
class FootprintPage extends ConsumerStatefulWidget {
  const FootprintPage({
    this.onOpenThread,
    this.onBack,
    this.embeddedInDesktopWorkbench = false,
    super.key,
  });

  final ValueChanged<ThreadSelection>? onOpenThread;
  final VoidCallback? onBack;
  final bool embeddedInDesktopWorkbench;

  @override
  ConsumerState<FootprintPage> createState() => _FootprintPageState();
}

class _FootprintPageState extends ConsumerState<FootprintPage> {
  int _activeTab = 0; // 0 = 阅读足迹, 1 = 本地草稿
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  String _searchQuery = '';
  bool _findBarOpen = false;

  // Tab 0 (阅读足迹) state
  bool _newRepliesOnly = false;
  String? _selectedBoardId;
  FootprintSort _sort = FootprintSort.recentRead;

  List<FootprintItem> _items = const <FootprintItem>[];
  List<BoardCollectionCount> _boardCounts = const <BoardCollectionCount>[];
  Set<String> _favoriteIds = const <String>{};
  Set<String> _draftThreadIds = const <String>{};
  bool _loading = true;
  static const _pageSize = 100;
  int _limit = _pageSize;
  bool _loadingMore = false;
  int _generation = 0;
  bool _hasMore = false;
  StreamSubscription<void>? _readSub;
  StreamSubscription<Set<String>>? _favIdsSub;

  // Tab 1 (本地草稿) state
  ComposeDraftKind? _selectedDraftKind;
  String? _selectedDraftBoardId;
  _DraftSort _draftSort = _DraftSort.recentUpdated;
  ComposeDraftStore? _draftStreamStore;
  StreamSubscription<List<ComposeDraft>>? _draftsSub;
  StreamSubscription<Map<String, int>>? _draftBoardCountsSub;
  List<ComposeDraft> _allDrafts = const <ComposeDraft>[];
  Map<String, int> _draftBoardCounts = const <String, int>{};
  bool _draftsLoaded = false;

  final GlobalKey _filterBtnKey = GlobalKey();
  final GlobalKey _draftFilterBtnKey = GlobalKey();
  ({String message, VoidCallback? onUndo, String? actionLabel})? _toast;
  Timer? _toastTimer;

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
    if (widget.onBack != null) {
      widget.onBack!();
      return true;
    }
    return false;
  }

  late final CollectionsKeyboardHandle _keyboardHandle;

  @override
  void initState() {
    super.initState();
    _applyLaunchIntentIfAny();
    _keyboardHandle = ref.read(collectionsKeyboardHandleProvider);
    _keyboardHandle.handleEscape = _handleEscape;
    _keyboardHandle.openFindBar = _openFindBar;
    _readSub = ref.read(profileStatsStoreProvider).readingChanges.listen((_) {
      if (mounted) {
        unawaited(_load());
        unawaited(_loadBoardCounts());
      }
    });
    _favIdsSub = ref
        .read(collectionsStoreProvider)
        .watchFavoriteThreadIds()
        .listen((ids) {
          if (mounted) setState(() => _favoriteIds = ids);
        });
    _ensureDraftStreams();
    unawaited(_load());
    unawaited(_loadBoardCounts());
  }

  void _applyLaunchIntentIfAny() {
    final intent = ref.read(footprintLaunchIntentProvider);
    if (intent == null) return;
    _activeTab = intent.initialTabIndex.clamp(0, 1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(footprintLaunchIntentProvider.notifier).set(null);
      }
    });
  }

  void _ensureDraftStreams() {
    final draftStore = ref.read(composeDraftStoreProvider);
    if (identical(_draftStreamStore, draftStore)) return;
    _draftStreamStore = draftStore;
    final siteId = ref.read(forumAdapterProvider).siteId;
    unawaited(_draftsSub?.cancel());
    _draftsSub = draftStore.watchAllDrafts(siteId).listen((items) {
      if (!mounted) return;
      final replyIds = <String>{
        for (final d in items)
          if (d.kind == ComposeDraftKind.reply &&
              d.threadId != null &&
              d.threadId!.isNotEmpty)
            d.threadId!,
      };
      setState(() {
        _allDrafts = items;
        _draftThreadIds = replyIds;
        _draftsLoaded = true;
      });
    });
    unawaited(_draftBoardCountsSub?.cancel());
    _draftBoardCountsSub = draftStore.watchDraftBoardCounts(siteId).listen((
      counts,
    ) {
      if (mounted) setState(() => _draftBoardCounts = counts);
    });
  }

  @override
  void dispose() {
    if (_keyboardHandle.handleEscape == _handleEscape) {
      _keyboardHandle.handleEscape = null;
      _keyboardHandle.openFindBar = null;
    }
    _toastTimer?.cancel();
    unawaited(_readSub?.cancel());
    unawaited(_favIdsSub?.cancel());
    unawaited(_draftsSub?.cancel());
    unawaited(_draftBoardCountsSub?.cancel());
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _loadBoardCounts() async {
    final siteId = ref.read(forumRepositoryProvider).siteId;
    final counts = await ref
        .read(profileStatsStoreProvider)
        .loadFootprintBoardCounts(siteId);
    if (mounted) {
      setState(() => _boardCounts = counts);
    }
  }

  Future<void> _load({bool reset = false, bool more = false}) async {
    final generation = ++_generation;
    if (reset) {
      _limit = _pageSize;
    }
    final offset = more ? _items.length : 0;
    final limit = more ? _pageSize : _limit;
    if (more) setState(() => _loadingMore = true);
    final siteId = ref.read(forumRepositoryProvider).siteId;
    final scope = _selectedBoardId == null
        ? const BoardScope.all()
        : BoardScope.only(<String>[_selectedBoardId!]);
    final items = await ref
        .read(profileStatsStoreProvider)
        .loadFootprint(
          siteId,
          limit: limit + 1,
          offset: offset,
          scope: scope,
          searchQuery: _searchQuery,
          hasNewRepliesOnly: _newRepliesOnly,
          sort: _sort,
        );
    if (mounted && generation == _generation) {
      setState(() {
        _hasMore = items.length > limit;
        _items = <FootprintItem>[if (more) ..._items, ...items.take(limit)];
        _limit = offset + limit;
        _loadingMore = false;
        _loading = false;
      });
    }
  }

  List<ComposeDraft> _filteredDrafts() {
    final needle = _searchQuery.trim().toLowerCase();
    final filtered = _allDrafts.where((d) {
      if (_selectedDraftKind != null && d.kind != _selectedDraftKind) {
        return false;
      }
      if (_selectedDraftBoardId != null &&
          _selectedDraftBoardId!.isNotEmpty &&
          d.boardId != _selectedDraftBoardId) {
        return false;
      }
      if (needle.isEmpty) return true;
      return d.subject.toLowerCase().contains(needle) ||
          d.threadTitle.toLowerCase().contains(needle) ||
          d.markdownBody.toLowerCase().contains(needle) ||
          (d.target?.authorName.toLowerCase().contains(needle) ?? false) ||
          d.boardName.toLowerCase().contains(needle);
    }).toList();
    filtered.sort(
      (a, b) => _draftSort == _DraftSort.recentUpdated
          ? b.updatedAt.compareTo(a.updatedAt)
          : b.createdAt.compareTo(a.createdAt),
    );
    return filtered;
  }

  List<BoardCollectionCount> _draftBoardCountEntries(BoardCatalog catalog) {
    final list = _draftBoardCounts.entries
        .where((e) => e.value > 0)
        .map(
          (e) => BoardCollectionCount(
            boardId: e.key,
            boardName: catalog.label(e.key),
            count: e.value,
          ),
        )
        .toList();
    list.sort((a, b) {
      final c = b.count.compareTo(a.count);
      return c != 0 ? c : a.boardName.compareTo(b.boardName);
    });
    return list;
  }

  void _clearSearch() {
    _searchCtrl.clear();
    _searchFocus.unfocus();
    setState(() => _searchQuery = '');
    unawaited(_load(reset: true));
  }

  void _resetFootprintFilters() {
    setState(() {
      _newRepliesOnly = false;
      _selectedBoardId = null;
    });
    unawaited(_load(reset: true));
  }

  void _resetDraftFilters() {
    setState(() {
      _selectedDraftKind = null;
      _selectedDraftBoardId = null;
    });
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
    _toastTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  void _openThread(
    FootprintItem item, {
    required PageLocator locator,
    bool openReplies = false,
  }) {
    FocusScope.of(context).unfocus();
    final selection = ThreadSelection(
      threadId: item.threadId,
      locator: locator,
      initialTitle: item.title,
      boardId: item.boardId,
      authorName: item.authorName,
      replyCount: item.replyCount,
      openReplies: openReplies,
    );
    if (widget.onOpenThread != null) {
      widget.onOpenThread!(selection);
    } else {
      ref.read(selectedThreadProvider.notifier).select(selection);
      ref.read(activeNavTabProvider.notifier).set(0);
    }
  }

  Future<void> _openFootprintDraft(FootprintItem item) async {
    final siteId = ref.read(forumAdapterProvider).siteId;
    final draft = await ref
        .read(composeDraftStoreProvider)
        .getThreadDraft(siteId, item.threadId);
    if (!mounted) return;
    final targetPostId = draft?.target?.postId;
    final hasTarget = targetPostId != null && targetPostId.isNotEmpty;
    final selection = ThreadSelection(
      threadId: item.threadId,
      locator: hasTarget
          ? ContainingPost(targetPostId)
          : threadTitleLocator(ref, item.lastReadPostId),
      initialTitle: item.title,
      boardId: item.boardId,
      authorName: item.authorName,
      replyCount: item.replyCount,
      openComposerOnEnter: true,
      spotlightOnEnter: hasTarget,
    );
    if (widget.onOpenThread != null) {
      widget.onOpenThread!(selection);
    } else {
      ref.read(selectedThreadProvider.notifier).select(selection);
      ref.read(activeNavTabProvider.notifier).set(0);
    }
  }

  Future<void> _openDraft(ComposeDraft draft) async {
    FocusScope.of(context).unfocus();
    if (draft.kind == ComposeDraftKind.reply &&
        draft.threadId != null &&
        draft.threadId!.isNotEmpty) {
      final hasTarget = draft.target != null && draft.target!.postId.isNotEmpty;
      final selection = ThreadSelection(
        threadId: draft.threadId!,
        locator: hasTarget
            ? ContainingPost(draft.target!.postId)
            : const LastPage(),
        initialTitle: draft.threadTitle.isNotEmpty ? draft.threadTitle : null,
        boardId: draft.boardId,
        openComposerOnEnter: true,
        spotlightOnEnter: hasTarget,
      );
      if (widget.onOpenThread != null) {
        widget.onOpenThread!(selection);
      } else {
        ref.read(selectedThreadProvider.notifier).select(selection);
        ref.read(activeNavTabProvider.notifier).set(0);
      }
      return;
    }

    // New thread draft -> open centered broadsheet modal directly.
    final boardName = draft.boardName.isNotEmpty
        ? draft.boardName
        : ref.read(boardCatalogProvider).label(draft.boardId);
    final res = await openNewThreadComposerModal(
      context,
      boardId: draft.boardId,
      boardName: boardName,
      initialDraft: draft,
    );
    if (res != null && res.threadId.isNotEmpty && mounted) {
      final selection = ThreadSelection(
        threadId: res.threadId,
        locator: const PageNumber(1),
        boardId: res.boardId ?? draft.boardId,
      );
      if (widget.onOpenThread != null) {
        widget.onOpenThread!(selection);
      } else {
        ref.read(selectedThreadProvider.notifier).select(selection);
        ref.read(activeNavTabProvider.notifier).set(0);
      }
    }
  }

  Future<void> _deleteDraftWithUndo(ComposeDraft draft) async {
    final store = ref.read(composeDraftStoreProvider);
    await store.deleteDraft(draft.id);
    if (!mounted) return;
    _showToast(
      '已删除草稿',
      actionLabel: '撤销',
      onUndo: () {
        unawaited(store.upsertDraft(draft));
      },
    );
  }

  Future<void> _showFilterMenu(BuildContext context) async {
    final isWide =
        MediaQuery.sizeOf(context).width >= DejavuThemeTokens.mediumBreakpoint;
    final anchorRect = editorialAnchorRectFromContext(
      _filterBtnKey.currentContext,
    );

    Widget buildBody(VoidCallback close) {
      return StatefulBuilder(
        builder: (ctx, setLocal) {
          final hasActive = _newRepliesOnly || _selectedBoardId != null;
          return EditorialArchiveFilterMenuBody(
            sectionTitle: '阅读状态',
            statusOptions:
                <({Key key, String label, bool selected, VoidCallback onTap})>[
                  (
                    key: const Key('footprint_filter_all_status'),
                    label: '全部足迹',
                    selected: !_newRepliesOnly,
                    onTap: () {
                      setState(() => _newRepliesOnly = false);
                      setLocal(() {});
                      unawaited(_load(reset: true));
                    },
                  ),
                  (
                    key: const Key('footprint_filter_new_replies'),
                    label: '仅看有新回复',
                    selected: _newRepliesOnly,
                    onTap: () {
                      setState(() => _newRepliesOnly = true);
                      setLocal(() {});
                      unawaited(_load(reset: true));
                    },
                  ),
                ],
            boardCounts: _boardCounts,
            selectedBoardId: _selectedBoardId,
            onSelectBoard: (bid) {
              setState(() => _selectedBoardId = bid);
              setLocal(() {});
              unawaited(_load(reset: true));
            },
            hasActiveFilters: hasActive,
            onReset: () {
              _resetFootprintFilters();
              close();
            },
            resetButtonKey: const Key('footprint_filter_reset_btn'),
            allBoardsKey: const Key('footprint_filter_board_all'),
            boardKeyPrefix: 'footprint_filter_board_',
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
        barrierLabel: '关闭足迹筛选',
        surfaceKey: const Key('footprint_filter_popover'),
        padding: const EdgeInsets.all(12),
        builder: (popCtx, close) => buildBody(close),
      );
      return;
    }

    await showEditorialAdaptiveSheet<void>(
      context: context,
      builder: (sheetCtx, _) => EditorialSheetContainer(
        title: '筛选阅读足迹',
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Material(
          type: MaterialType.transparency,
          child: buildBody(() => Navigator.of(sheetCtx).pop()),
        ),
      ),
    );
  }

  Future<void> _showDraftFilterMenu(
    BuildContext context,
    List<BoardCollectionCount> draftBoards,
  ) async {
    final isWide =
        MediaQuery.sizeOf(context).width >= DejavuThemeTokens.mediumBreakpoint;
    final anchorRect = editorialAnchorRectFromContext(
      _draftFilterBtnKey.currentContext,
    );

    Widget buildBody(VoidCallback close) {
      return StatefulBuilder(
        builder: (ctx, setLocal) {
          final hasActive =
              _selectedDraftKind != null || _selectedDraftBoardId != null;
          return EditorialArchiveFilterMenuBody(
            sectionTitle: '草稿类型',
            statusOptions:
                <({Key key, String label, bool selected, VoidCallback onTap})>[
                  (
                    key: const Key('draft_filter_kind_all'),
                    label: '全部草稿',
                    selected: _selectedDraftKind == null,
                    onTap: () {
                      setState(() => _selectedDraftKind = null);
                      setLocal(() {});
                    },
                  ),
                  (
                    key: const Key('draft_filter_kind_new'),
                    label: '仅看发新帖',
                    selected: _selectedDraftKind == ComposeDraftKind.newThread,
                    onTap: () {
                      setState(
                        () => _selectedDraftKind = ComposeDraftKind.newThread,
                      );
                      setLocal(() {});
                    },
                  ),
                  (
                    key: const Key('draft_filter_kind_reply'),
                    label: '仅看回帖',
                    selected: _selectedDraftKind == ComposeDraftKind.reply,
                    onTap: () {
                      setState(
                        () => _selectedDraftKind = ComposeDraftKind.reply,
                      );
                      setLocal(() {});
                    },
                  ),
                ],
            boardCounts: draftBoards,
            selectedBoardId: _selectedDraftBoardId,
            onSelectBoard: (bid) {
              setState(() => _selectedDraftBoardId = bid);
              setLocal(() {});
            },
            hasActiveFilters: hasActive,
            onReset: () {
              _resetDraftFilters();
              close();
            },
            resetButtonKey: const Key('draft_filter_reset_btn'),
            allBoardsKey: const Key('draft_filter_board_all'),
            boardKeyPrefix: 'draft_filter_board_',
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
        barrierLabel: '关闭草稿筛选',
        surfaceKey: const Key('draft_filter_popover'),
        padding: const EdgeInsets.all(12),
        builder: (popCtx, close) => buildBody(close),
      );
      return;
    }

    await showEditorialAdaptiveSheet<void>(
      context: context,
      builder: (sheetCtx, _) => EditorialSheetContainer(
        title: '筛选本地草稿',
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Material(
          type: MaterialType.transparency,
          child: buildBody(() => Navigator.of(sheetCtx).pop()),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // React to deep-link intents even when FootprintPage is already mounted.
    final pendingIntent = ref.watch(footprintLaunchIntentProvider);
    if (pendingIntent != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          _activeTab = pendingIntent.initialTabIndex.clamp(0, 1);
        });
        ref.read(footprintLaunchIntentProvider.notifier).set(null);
      });
    }

    _ensureDraftStreams();

    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final catalog = ref.watch(boardCatalogProvider);
    final hasQuery = _searchQuery.trim().isNotEmpty;

    final totalFootprintCount = _boardCounts.fold<int>(
      0,
      (sum, b) => sum + b.count,
    );
    final footprintActiveFilterCount =
        (_newRepliesOnly ? 1 : 0) + (_selectedBoardId != null ? 1 : 0);
    final footprintCount = hasQuery || footprintActiveFilterCount > 0
        ? _items.length
        : (totalFootprintCount > _items.length
              ? totalFootprintCount
              : _items.length);
    final hasFooterMeta =
        !hasQuery && footprintActiveFilterCount == 0 && _hasMore;
    final footprintBadgeLabel =
        hasFooterMeta && totalFootprintCount <= _items.length
        ? '$footprintCount+ 帖'
        : '$footprintCount 帖';

    final drafts = _filteredDrafts();
    final draftBoards = _draftBoardCountEntries(catalog);

    return ColoredBox(
      color: tokens.bgCanvas,
      child: SafeArea(
        top: !widget.embeddedInDesktopWorkbench,
        bottom: false,
        child: Stack(
          children: <Widget>[
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _buildTopBar(
                  tokens,
                  type,
                  badgeLabel: _activeTab == 0
                      ? footprintBadgeLabel
                      : '永不淘汰 · ${_allDrafts.length}',
                ),
                if (_findBarOpen)
                  EditorialContextualFindBar(
                    scopeLabel: '足迹/草稿',
                    fieldKey: const Key('footprint_search_field'),
                    clearKey: const Key('footprint_search_clear'),
                    closeKey: const Key('footprint_search_close'),
                    promoteKey: const Key('footprint_search_promote_global'),
                    controller: _searchCtrl,
                    focusNode: _searchFocus,
                    query: _searchQuery,
                    hintText: '筛选读过的标题、作者、末回人或本地草稿…',
                    statusText: hasQuery
                        ? '${_activeTab == 0 ? footprintCount : drafts.length} 项'
                        : null,
                    onChanged: (value) {
                      setState(() => _searchQuery = value);
                      unawaited(_load(reset: true));
                    },
                    onClear: _clearSearch,
                    onClose: _closeFindBar,
                    onPromoteToGlobalSearch: () => ref
                        .read(globalSearchLauncherProvider)
                        .openSearch
                        ?.call(initialQuery: _searchQuery.trim()),
                  )
                else if (hasQuery)
                  EditorialActiveFilterReminderStrip(
                    scopeLabel: '足迹/草稿',
                    query: _searchQuery.trim(),
                    resultSummary:
                        '${_activeTab == 0 ? footprintCount : drafts.length} 项',
                    onEdit: _openFindBar,
                    onClear: _clearSearch,
                    onPromoteToGlobalSearch: () => ref
                        .read(globalSearchLauncherProvider)
                        .openSearch
                        ?.call(initialQuery: _searchQuery.trim()),
                  ),
                _buildDualTabs(
                  tokens,
                  type,
                  footprintCount: footprintCount,
                  draftCount: drafts.length,
                  hasQuery: hasQuery,
                ),
                Expanded(
                  child: _activeTab == 0
                      ? _buildFootprintTab(
                          tokens: tokens,
                          type: type,
                          catalog: catalog,
                          hasQuery: hasQuery,
                          oppositeMatches: drafts.length,
                        )
                      : _buildDraftsTab(
                          tokens: tokens,
                          type: type,
                          catalog: catalog,
                          drafts: drafts,
                          draftBoards: draftBoards,
                          hasQuery: hasQuery,
                          oppositeMatches: _items.length,
                        ),
                ),
              ],
            ),
            if (_toast != null)
              Positioned(
                left: 16,
                right: 16,
                bottom: 18,
                child: Center(
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 420),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.isDark
                          ? tokens.bgActive
                          : tokens.inkPrimary,
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rPill,
                      ),
                      border: Border.all(
                        color: tokens.isDark
                            ? tokens.borderStrong
                            : Colors.transparent,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            _toast!.message,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: type.uiLabel.copyWith(
                              fontSize: 12.5,
                              color: tokens.isDark
                                  ? tokens.inkPrimary
                                  : tokens.bgSurface,
                            ),
                          ),
                        ),
                        if (_toast!.actionLabel != null &&
                            _toast!.onUndo != null) ...<Widget>[
                          const SizedBox(width: 10),
                          InkWell(
                            onTap: () {
                              final fn = _toast!.onUndo!;
                              setState(() => _toast = null);
                              fn();
                            },
                            child: Text(
                              _toast!.actionLabel!,
                              style: type.uiLabel.copyWith(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: tokens.accentPrimary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildDualTabs(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required int footprintCount,
    required int draftCount,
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
          ? 'footprint_tab_history'
          : 'footprint_tab_drafts';
      final countKey = index == 0
          ? 'footprint_tab_history_count'
          : 'footprint_tab_draft_count';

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
            title: '阅读足迹',
            subtitle: '本地记录',
            subIcon: FLucideIcons.history,
            count: footprintCount,
          ),
          buildTab(
            index: 1,
            title: '本地草稿',
            subtitle: '永不淘汰',
            subIcon: FLucideIcons.penLine,
            count: draftCount,
          ),
        ],
      ),
    );
  }

  Widget _buildFootprintTab({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required BoardCatalog catalog,
    required bool hasQuery,
    required int oppositeMatches,
  }) {
    final adapter = ref.watch(forumAdapterProvider);
    final avatarCache = ref.watch(avatarCacheProvider);
    final trade = ref.watch(tradeExtensionProvider);
    final favIds = _favoriteIds;

    final activeFilterCount =
        (_newRepliesOnly ? 1 : 0) + (_selectedBoardId != null ? 1 : 0);
    final hasActiveFilters = activeFilterCount > 0;

    String filterLabel() {
      if (activeFilterCount == 0) return '全部筛选';
      if (activeFilterCount == 1) {
        if (_newRepliesOnly) return '有新回复';
        final match = _boardCounts
            .where((b) => b.boardId == _selectedBoardId)
            .firstOrNull;
        return match?.boardName ?? catalog.label(_selectedBoardId!);
      }
      return '已筛选 · $activeFilterCount';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Symmetrical dual-control minimal toolbar (`[全部筛选 ▾]` | `[最近读 | 末回序]`)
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
                        key: const Key('footprint_filter_btn'),
                        anchorKey: _filterBtnKey,
                        icon: FLucideIcons.listFilter,
                        label: filterLabel(),
                        active: hasActiveFilters,
                        onTap: () => unawaited(_showFilterMenu(context)),
                      ),
                    ),
                    if (hasActiveFilters &&
                        MediaQuery.sizeOf(context).width >= 420) ...<Widget>[
                      const SizedBox(width: 6),
                      GestureDetector(
                        key: const Key('footprint_filter_reset_inline'),
                        onTap: _resetFootprintFilters,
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
              EditorialDualSegmentToggle<FootprintSort>(
                key: const Key('footprint_sort_toggle'),
                value: _sort,
                firstValue: FootprintSort.recentRead,
                firstLabel: '最近读',
                firstKey: const Key('footprint_sort_recent'),
                secondValue: FootprintSort.lastReply,
                secondLabel: '末回序',
                secondKey: const Key('footprint_sort_reply'),
                onChanged: (next) {
                  if (next == _sort) return;
                  setState(() => _sort = next);
                  unawaited(_load(reset: true));
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: ColoredBox(
            color: tokens.bgSurface,
            child: _loading
                ? _buildSkeletonList()
                : _items.isEmpty
                ? _buildEmptyState(
                    hasQuery: hasQuery,
                    hasActiveFilters: hasActiveFilters,
                    oppositeMatches: oppositeMatches,
                  )
                : ListView.builder(
                    itemCount: _items.length + (_hasMore ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == _items.length) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          child: EditorialButton(
                            label: '加载更多足迹',
                            compact: true,
                            variant: EditorialButtonVariant.subtle,
                            onPressed: _loadingMore
                                ? null
                                : () => unawaited(_load(more: true)),
                          ),
                        );
                      }
                      final item = _items[index];
                      final summary = item.toThreadSummary();
                      final readState = item.hasNewReplies
                          ? ThreadReadVisualState.hasNewReplies
                          : ThreadReadVisualState.caughtUp;
                      final hasDraft = _draftThreadIds.contains(item.threadId);
                      return EditorialFeedRow(
                        key: ValueKey<String>('footprint_row_${item.threadId}'),
                        thread: summary,
                        readState: readState,
                        selected: false,
                        hasAiSummary: item.hasAiSummary,
                        avatarCache: avatarCache,
                        avatarUri: item.hasLocalMeta && item.authorId.isNotEmpty
                            ? adapter.avatarUri(item.authorId)
                            : null,
                        tradeExtension: trade,
                        boardBadgeLabel: item.boardId.isNotEmpty
                            ? catalog.label(item.boardId)
                            : null,
                        uncachedRemoteMeta: !item.hasLocalMeta,
                        uncachedMetaLabel: '本地未缓存详情',
                        uncachedSealGlyph: '迹',
                        noteCount: item.noteCount,
                        hasDraft: hasDraft,
                        onTapDraft: hasDraft
                            ? () => unawaited(_openFootprintDraft(item))
                            : null,
                        onTapNoteCount: item.noteCount > 0
                            ? () {
                                ref
                                    .read(
                                      collectionsLaunchIntentProvider.notifier,
                                    )
                                    .set(
                                      CollectionsLaunchIntent(
                                        initialTabIndex: 1,
                                        focusThreadId: item.threadId,
                                      ),
                                    );
                                ref
                                    .read(meWorkspaceSectionProvider.notifier)
                                    .set(MeWorkspaceSection.collections);
                              }
                            : null,
                        isFavorited: favIds.contains(item.threadId),
                        enableSwipeActions: false,
                        onOpenThread: () => _openThread(
                          item,
                          locator: threadTitleLocator(ref, item.lastReadPostId),
                        ),
                        onOpenReplies: () => _openThread(
                          item,
                          locator: item.replyCount > 0
                              ? const LastPage()
                              : const PageNumber(1),
                          openReplies: true,
                        ),
                        onPrefetchIntent: () {},
                        onCopyLink: () {
                          unawaited(
                            Clipboard.setData(
                              ClipboardData(
                                text: adapter
                                    .threadWebUri(item.threadId)
                                    .toString(),
                              ),
                            ),
                          );
                          _showToast('已复制帖子链接');
                        },
                        onOpenInBrowser: () {
                          unawaited(
                            launchUrl(
                              adapter.threadWebUri(item.threadId),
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

  Widget _buildDraftsTab({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required BoardCatalog catalog,
    required List<ComposeDraft> drafts,
    required List<BoardCollectionCount> draftBoards,
    required bool hasQuery,
    required int oppositeMatches,
  }) {
    final activeFilterCount =
        (_selectedDraftKind != null ? 1 : 0) +
        (_selectedDraftBoardId != null ? 1 : 0);
    final hasActiveFilters = activeFilterCount > 0;

    String draftFilterLabel() {
      if (activeFilterCount == 0) return '全部筛选';
      if (activeFilterCount == 1) {
        if (_selectedDraftKind == ComposeDraftKind.newThread) return '发新帖';
        if (_selectedDraftKind == ComposeDraftKind.reply) return '回帖';
        final match = draftBoards
            .where((b) => b.boardId == _selectedDraftBoardId)
            .firstOrNull;
        return match?.boardName ?? catalog.label(_selectedDraftBoardId!);
      }
      return '已筛选 · $activeFilterCount';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Symmetrical dual-control minimal toolbar matching 主题收藏 / 阅读足迹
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
                        key: const Key('draft_filter_btn'),
                        anchorKey: _draftFilterBtnKey,
                        icon: FLucideIcons.listFilter,
                        label: draftFilterLabel(),
                        active: hasActiveFilters,
                        onTap: () => unawaited(
                          _showDraftFilterMenu(context, draftBoards),
                        ),
                      ),
                    ),
                    if (hasActiveFilters &&
                        MediaQuery.sizeOf(context).width >= 420) ...<Widget>[
                      const SizedBox(width: 6),
                      GestureDetector(
                        key: const Key('draft_filter_reset_inline'),
                        onTap: _resetDraftFilters,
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
              EditorialDualSegmentToggle<_DraftSort>(
                key: const Key('draft_sort_toggle'),
                value: _draftSort,
                firstValue: _DraftSort.recentUpdated,
                firstLabel: '最近改',
                firstKey: const Key('draft_sort_updated'),
                secondValue: _DraftSort.createdTime,
                secondLabel: '创建序',
                secondKey: const Key('draft_sort_created'),
                onChanged: (next) {
                  if (next == _draftSort) return;
                  setState(() => _draftSort = next);
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: !_draftsLoaded && drafts.isEmpty
              ? _buildSkeletonList()
              : drafts.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        EditorialEmptyState(
                          icon: hasQuery
                              ? FLucideIcons.searchX
                              : (hasActiveFilters
                                    ? FLucideIcons.listFilter
                                    : FLucideIcons.fileEdit),
                          title: hasQuery
                              ? '本地草稿未命中「${_searchQuery.trim()}」'
                              : (hasActiveFilters ? '当前筛选条件下暂无本地草稿' : '暂无本地草稿'),
                          subtitle: hasQuery
                              ? (oppositeMatches > 0
                                    ? '「阅读足迹」中存在 $oppositeMatches 条匹配结果'
                                    : '尝试换一个关键词或清空筛选条件')
                              : (hasActiveFilters
                                    ? '可清空筛选条件查看全部本地草稿'
                                    : '在读帖页或版块顶栏开始撰写，关闭或离开时会自动安全保存在本机且永不淘汰'),
                        ),
                        if (hasQuery && oppositeMatches > 0) ...<Widget>[
                          const SizedBox(height: 12),
                          EditorialButton(
                            label: '查看「阅读足迹」($oppositeMatches)',
                            variant: EditorialButtonVariant.subtle,
                            compact: true,
                            onPressed: () => setState(() => _activeTab = 0),
                          ),
                        ] else if (hasActiveFilters) ...<Widget>[
                          const SizedBox(height: 12),
                          EditorialButton(
                            key: const Key('draft_empty_clear_filter'),
                            label: '清空筛选',
                            variant: EditorialButtonVariant.subtle,
                            compact: true,
                            onPressed: _resetDraftFilters,
                          ),
                        ],
                      ],
                    ),
                  ),
                )
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: DejavuThemeTokens.maxReadingWidth,
                    ),
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      itemCount: drafts.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final draft = drafts[index];
                        return _DraftCard(
                          draft: draft,
                          boardLabel: draft.boardName.isNotEmpty
                              ? draft.boardName
                              : catalog.label(draft.boardId),
                          onOpen: () => unawaited(_openDraft(draft)),
                          onDelete: () =>
                              unawaited(_deleteDraftWithUndo(draft)),
                        );
                      },
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildTopBar(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required String badgeLabel,
  }) {
    final canPop = widget.onBack != null || Navigator.of(context).canPop();
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Row(
        children: <Widget>[
          if (!widget.embeddedInDesktopWorkbench && canPop) ...<Widget>[
            IconButton(
              key: const Key('footprint_back_btn'),
              tooltip: '返回',
              onPressed: () {
                if (widget.onBack != null) {
                  widget.onBack!();
                } else {
                  unawaited(Navigator.of(context).maybePop());
                }
              },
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
                  'FOOTPRINT',
                  style: type.microCaps.copyWith(color: tokens.inkMuted),
                ),
                Text(
                  '足迹',
                  style: type.sectionHeading.copyWith(color: tokens.inkPrimary),
                ),
              ],
            ),
          ),
          Container(
            key: const Key('footprint_count_badge'),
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
                  _activeTab == 0 ? FLucideIcons.history : FLucideIcons.penLine,
                  size: 12,
                  color: tokens.inkSecondary,
                ),
                const SizedBox(width: 4),
                Text(
                  badgeLabel,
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
            buttonKey: const Key('footprint_find_toggle_btn'),
            active: _findBarOpen,
            hasActiveQuery: _searchQuery.trim().isNotEmpty,
            tooltip: '在足迹与草稿中查找 (Ctrl+F)',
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

  Widget _buildEmptyState({
    required bool hasQuery,
    required bool hasActiveFilters,
    required int oppositeMatches,
  }) {
    if (hasQuery) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              EditorialEmptyState(
                icon: FLucideIcons.searchX,
                title: '未找到「${_searchQuery.trim()}」相关足迹',
                subtitle: oppositeMatches > 0
                    ? '「本地草稿」中存在 $oppositeMatches 条匹配结果'
                    : '尝试换一个关键词或清空筛选条件',
              ),
              if (oppositeMatches > 0) ...<Widget>[
                const SizedBox(height: 12),
                EditorialButton(
                  label: '查看「本地草稿」($oppositeMatches)',
                  variant: EditorialButtonVariant.subtle,
                  compact: true,
                  onPressed: () => setState(() => _activeTab = 1),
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
                  : FLucideIcons.clock,
              title: hasActiveFilters ? '当前筛选条件下暂无阅读足迹' : '暂无阅读足迹',
              subtitle: hasActiveFilters
                  ? '可清空筛选条件查看全部本地阅读记录'
                  : '浏览任意帖子后，这里会自动记录你的阅读断点与时间线。',
            ),
            if (hasActiveFilters) ...<Widget>[
              const SizedBox(height: 12),
              EditorialButton(
                key: const Key('footprint_empty_clear_filter'),
                label: '清空筛选',
                variant: EditorialButtonVariant.subtle,
                compact: true,
                onPressed: _resetFootprintFilters,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DraftCard extends StatelessWidget {
  const _DraftCard({
    required this.draft,
    required this.boardLabel,
    required this.onOpen,
    required this.onDelete,
  });

  final ComposeDraft draft;
  final String boardLabel;
  final VoidCallback onOpen;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final isNew = draft.kind == ComposeDraftKind.newThread;
    final title = isNew
        ? (draft.subject.trim().isNotEmpty ? draft.subject.trim() : '未命名新主题')
        : (draft.threadTitle.trim().isNotEmpty
              ? draft.threadTitle.trim()
              : '主题 #${draft.threadId ?? ''}');
    final preview = draft.markdownBody.replaceAll(RegExp(r'\s+'), ' ').trim();
    final updated = draft.updatedAt.toLocal();
    final timeStr =
        '${updated.month.toString().padLeft(2, '0')}-${updated.day.toString().padLeft(2, '0')} '
        '${updated.hour.toString().padLeft(2, '0')}:${updated.minute.toString().padLeft(2, '0')}';

    return DejavuSurface(
      borderRadius: DejavuThemeTokens.rSm,
      child: InkWell(
        key: ValueKey<String>('draft_card_${draft.id}'),
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.accentPrimarySoft,
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rXs,
                      ),
                      border: Border.all(color: tokens.accentPrimaryBorder),
                    ),
                    child: Text(
                      isNew ? '发新帖' : '回帖',
                      style: type.metaMono.copyWith(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: tokens.accentPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      boardLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.metaMono.copyWith(
                        fontSize: 11,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ),
                  Text(
                    timeStr,
                    style: type.metaMono.copyWith(
                      fontSize: 10.5,
                      color: tokens.inkMuted,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Tooltip(
                    message: '删除草稿',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rXs,
                      ),
                      onTap: onDelete,
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          FLucideIcons.trash2,
                          size: 14,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: type.feedTitle.copyWith(
                  fontWeight: FontWeight.w600,
                  color: tokens.inkPrimary,
                ),
              ),
              if (draft.target != null) ...<Widget>[
                const SizedBox(height: 4),
                Text(
                  '${draft.targetMode == ReplyTargetMode.quote ? '引用' : '回复'} '
                  '${draft.target!.floor != null ? '#${draft.target!.floor} ' : ''}'
                  '${draft.target!.authorName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.metaMono.copyWith(
                    fontSize: 11,
                    color: tokens.accentPrimary,
                  ),
                ),
              ],
              if (preview.isNotEmpty) ...<Widget>[
                const SizedBox(height: 5),
                Text(
                  preview,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: type.quoteBody.copyWith(
                    fontSize: 13,
                    color: tokens.inkSecondary,
                  ),
                ),
              ],
              const SizedBox(height: 6),
              Row(
                children: <Widget>[
                  Text(
                    '${draft.bodyCharCount} 字'
                    '${draft.attachments.isNotEmpty ? ' · ${draft.attachments.length} 张配图' : ''}',
                    style: type.metaMono.copyWith(
                      fontSize: 10.5,
                      color: tokens.inkMuted,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '继续编辑 →',
                    style: type.uiLabel.copyWith(
                      fontSize: 11.5,
                      color: tokens.accentPrimary,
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
}
