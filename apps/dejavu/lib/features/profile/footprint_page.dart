import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/semantic/seed.dart';
import '../../core/providers.dart';
import '../collections/archive_toolbar_widgets.dart';
import '../feed/feed_row.dart';
import '../search/contextual_find_bar.dart';

/// Local reading footprint archive ("足迹") aligned with Collections ("收藏")
/// and My Activity ("发言") visual language.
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

  ComposeDraftStore? _draftStreamStore;
  StreamSubscription<Set<String>>? _draftIdsSub;

  final GlobalKey _filterBtnKey = GlobalKey();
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

  void _ensureDraftStreams() {
    final draftStore = ref.read(composeDraftStoreProvider);
    if (identical(_draftStreamStore, draftStore)) return;
    _draftStreamStore = draftStore;
    final siteId = ref.read(forumAdapterProvider).siteId;
    unawaited(_draftIdsSub?.cancel());
    _draftIdsSub = draftStore.watchDraftThreadIds(siteId).listen((ids) {
      if (mounted) setState(() => _draftThreadIds = ids);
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
    unawaited(_draftIdsSub?.cancel());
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

  Future<void> _showFilterMenu(BuildContext context) async {
    final profile = DejavuLayoutProfile.of(context);
    final isWide =
        profile.usesMasterDetail && !profile.prefersFullscreenCompactModals;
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
            isBoardHidden: (bid) => !ref.read(isBoardVisibleProvider)(bid),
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

  @override
  Widget build(BuildContext context) {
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
                _buildTopBar(tokens, type, badgeLabel: footprintBadgeLabel),
                if (_findBarOpen)
                  EditorialContextualFindBar(
                    scopeLabel: '阅读足迹',
                    fieldKey: const Key('footprint_search_field'),
                    clearKey: const Key('footprint_search_clear'),
                    closeKey: const Key('footprint_search_close'),
                    promoteKey: const Key('footprint_search_promote_global'),
                    controller: _searchCtrl,
                    focusNode: _searchFocus,
                    query: _searchQuery,
                    hintText: '筛选读过的标题、作者或末回人…',
                    statusText: hasQuery ? '$footprintCount 项' : null,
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
                    scopeLabel: '阅读足迹',
                    query: _searchQuery.trim(),
                    resultSummary: '$footprintCount 项',
                    onEdit: _openFindBar,
                    onClear: _clearSearch,
                    onPromoteToGlobalSearch: () => ref
                        .read(globalSearchLauncherProvider)
                        .openSearch
                        ?.call(initialQuery: _searchQuery.trim()),
                  ),
                Expanded(
                  child: _buildFootprintTab(
                    tokens: tokens,
                    type: type,
                    catalog: catalog,
                    hasQuery: hasQuery,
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

  Widget _buildFootprintTab({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required BoardCatalog catalog,
    required bool hasQuery,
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
                  FLucideIcons.history,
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
            tooltip: '在阅读足迹中查找 (Ctrl+F)',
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
  }) {
    if (hasQuery) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: EditorialEmptyState(
            icon: FLucideIcons.searchX,
            title: '未找到「${_searchQuery.trim()}」相关足迹',
            subtitle: '尝试换一个关键词或清空筛选条件',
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
