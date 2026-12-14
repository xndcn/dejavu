import 'dart:async';
import 'dart:math' as math;

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ai_task_orchestrator.dart';
import '../../core/forum_link_router.dart';
import '../../core/providers.dart';
import '../../core/settings_state.dart';
import '../debug/debug_ai_run_inspector.dart';
import '../reader/thread_peek_sheet.dart';
import '../settings/settings_subpages.dart' show AiEngineSettingsPage;
import 'ai_studio_ui_bridge.dart';
import 'ai_task_companion_widgets.dart';
import 'daily_rail_panel.dart';
import 'daily_recap_view.dart';
import 'daily_today_view.dart';
import 'reader_memory_sheet.dart';

enum _PastDayTab { recap, catchup }

class IntelligenceHubPage extends ConsumerStatefulWidget {
  const IntelligenceHubPage({
    required this.onOpenThread,
    required this.onOpenSettings,
    this.providerBuilder,
    this.clock = DateTime.now,
    super.key,
  });

  final ValueChanged<ThreadSelection> onOpenThread;
  final VoidCallback onOpenSettings;
  final LlmProviderBuilder? providerBuilder;
  final DateTime Function() clock;

  @override
  ConsumerState<IntelligenceHubPage> createState() =>
      _IntelligenceHubPageState();
}

class _IntelligenceHubPageState extends ConsumerState<IntelligenceHubPage> {
  late final DateTime _now = widget.clock().toLocal();
  late final List<String> _dates = <String>[
    for (var i = 0; i < 14; i++)
      localDateKey(DateTime(_now.year, _now.month, _now.day - i)),
  ];

  _PastDayTab _pastDayTab = _PastDayTab.recap;
  final Set<String> _datesWithFootprint = <String>{};
  LivingArtifact? _dailyArtifact;
  bool _todayHasUnseen = false;
  final Map<String, bool> _boardHasUnseenToday = <String, bool>{};
  bool _showingLegacyCompat = false;
  int _preOpenSeenUpToMs = 0;
  int _localActiveCount = 0;
  PastDayLocalStats _pastDayLocalStats = const PastDayLocalStats(
    footprints: <AgentDailyFootprintDetail>[],
    afterActivityCount: 0,
    sameBoardActiveCount: 0,
  );

  // Local staleness & invalidation state computed purely from Drift cache.
  final Map<String, int> _currentMaxFloorByTid = <String, int>{};
  final Set<String> _invalidatedCardIds = <String>{};
  final Set<String> _regeneratingCardIds = <String>{};
  final Set<String> _resolvingDreamProposalIds = <String>{};
  Future<void> _dreamMutationQueue = Future<void>.value();

  // Keyboard navigation state.
  String? _focusedCardId;
  IntelligenceHubKeyboardHandle? _hubHandle;

  final ScrollController _bodyScrollController = ScrollController();
  bool _compactChromeCollapsed = false;
  double _lastScrollOffset = 0;

  String? _localNotice;
  String? _loadedDateKey;
  String? _loadedBoardId;
  int _loadEpoch = 0;
  String get _selectedDate {
    final stored = ref.read(selectedHubDateProvider);
    return _dates.contains(stored) ? stored : _dates.first;
  }

  String get _selectedBoardId {
    final visible = ref.read(visibleRootBoardsProvider);
    final stored = ref.read(selectedHubBoardIdProvider);
    if (visible.any((b) => b.id == stored)) return stored;
    return visible.firstOrNull?.id ??
        ref.read(boardCatalogProvider).roots.firstOrNull?.id ??
        '';
  }

  bool get _isToday => _selectedDate == _dates.first;
  String get _siteId => ref.read(forumRepositoryProvider).siteId;
  @override
  void initState() {
    super.initState();
    final handle = ref.read(intelligenceHubKeyboardHandleProvider);
    _hubHandle = handle;
    handle.handleEscape = _handleEscapeKey;
    handle.triggerCatchup = _handleTriggerCatchupShortcut;
    handle.moveNextCard = () => _moveCardFocus(1);
    handle.movePrevCard = () => _moveCardFocus(-1);
    handle.openFocusedCard = _openFocusedCard;
    handle.dismissFocusedCard = _dismissFocusedCard;
    unawaited(_loadInitialData());
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncViewContext());
  }

  @override
  void dispose() {
    _bodyScrollController.dispose();
    final handle = _hubHandle;
    if (handle != null && handle.handleEscape == _handleEscapeKey) {
      handle
        ..handleEscape = null
        ..triggerCatchup = null
        ..moveNextCard = null
        ..movePrevCard = null
        ..openFocusedCard = null
        ..dismissFocusedCard = null;
    }
    super.dispose();
  }

  void _syncViewContext() {
    if (!mounted) return;
    ref
        .read(aiTaskOrchestratorProvider.notifier)
        .updateActiveViewContext(
          AiActiveViewContext(
            navTab: 1,
            onThreadRoute: false,
            hubDateKey: _selectedDate,
            hubBoardId: _selectedBoardId,
          ),
        );
  }

  bool _handleEscapeKey() {
    if (_focusedCardId != null) {
      setState(() => _focusedCardId = null);
      return true;
    }
    return false;
  }

  bool _handleBodyScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    final offset = notification.metrics.pixels;
    final delta = offset - _lastScrollOffset;
    _lastScrollOffset = offset;
    if (offset <= 16) {
      if (_compactChromeCollapsed) {
        setState(() => _compactChromeCollapsed = false);
      }
      return false;
    }
    if (delta > 12 && offset > 48 && !_compactChromeCollapsed) {
      setState(() => _compactChromeCollapsed = true);
    } else if (delta < -10 && _compactChromeCollapsed) {
      setState(() => _compactChromeCollapsed = false);
    }
    return false;
  }

  void _handleTriggerCatchupShortcut() {
    if (!mounted) return;
    if (_isToday) {
      unawaited(_triggerDailyRun());
    }
  }

  bool get _isViewingCatchupCards =>
      _isToday ||
      _pastDayLocalStats.footprints.isEmpty ||
      _pastDayTab == _PastDayTab.catchup;

  List<CatchupCard> get _visibleOrderedCards {
    if (!_isViewingCatchupCards) return const <CatchupCard>[];
    final catchup = _dailyArtifact?.payload.catchup;
    if (catchup == null) return const <CatchupCard>[];
    return <CatchupCard>[
      for (final ed in catchup.editions.reversed) ...ed.cards,
    ];
  }

  void _moveCardFocus(int delta) {
    final cards = _visibleOrderedCards;
    if (cards.isEmpty) return;
    final idx = _focusedCardId == null
        ? -1
        : cards.indexWhere((c) => c.id == _focusedCardId);
    final nextIdx = idx < 0
        ? (delta > 0 ? 0 : cards.length - 1)
        : (idx + delta).clamp(0, cards.length - 1);
    setState(() => _focusedCardId = cards[nextIdx].id);
  }

  void _openFocusedCard() {
    if (!_isViewingCatchupCards || _focusedCardId == null) return;
    final card = _visibleOrderedCards
        .where((c) => c.id == _focusedCardId)
        .firstOrNull;
    if (card == null) return;
    final f = card.jumpToFloor ?? card.fromFloor;
    _jumpToCardFloor(card, f, card.postIdByFloor[f]);
  }

  void _dismissFocusedCard() {
    if (!_isViewingCatchupCards || _focusedCardId == null) return;
    final card = _visibleOrderedCards
        .where((c) => c.id == _focusedCardId)
        .firstOrNull;
    if (card == null) return;
    unawaited(_toggleCardDismissed(card));
  }
  // ── Zero-Token, Zero-Network Local Loading ────────────────────────────────

  Future<void> _loadInitialData() async {
    await _reloadFootprintDatesForBoard(_selectedBoardId);
    if (!mounted) return;
    await _loadDateState(
      _selectedDate,
      boardId: _selectedBoardId,
      resetPreOpenSeen: true,
    );
  }

  Future<void> _reloadFootprintDatesForBoard(String boardId) async {
    final repo = ref.read(forumRepositoryProvider);
    final catalog = ref.read(boardCatalogProvider);
    final targetRoot = boardId.isEmpty ? '' : catalog.rootOf(boardId);
    final footprintDates = <String>{};
    for (final d in _dates.skip(1)) {
      final reads = await repo.loadDailyReads(d);
      if (reads.isEmpty) continue;
      if (targetRoot.isEmpty) {
        footprintDates.add(d);
        continue;
      }
      for (final r in reads) {
        final meta = await repo.cachedThread(r.threadId);
        final bid = meta?.boardId ?? '';
        if (bid.isNotEmpty && catalog.rootOf(bid) == targetRoot) {
          footprintDates.add(d);
          break;
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _datesWithFootprint
        ..clear()
        ..addAll(footprintDates);
    });
  }

  Future<({LivingArtifact? artifact, bool isLegacyCompat})>
  _loadDailyWithLegacyCompat(
    LivingArtifactStore store,
    String dateKey,
    String boardId,
    BoardCatalog catalog,
  ) async {
    final scoped = await store.loadDaily(
      _siteId,
      dateKey,
      boardId: boardId.isEmpty ? null : boardId,
    );
    if (scoped != null) {
      return (artifact: scoped, isLegacyCompat: false);
    }
    if (boardId.isEmpty) {
      return (artifact: null, isLegacyCompat: false);
    }
    final legacy = await store.loadDaily(_siteId, dateKey);
    if (legacy == null) {
      return (artifact: null, isLegacyCompat: false);
    }
    final filtered = legacy.filterLegacyDailyForBoard(boardId, catalog);
    return (artifact: filtered, isLegacyCompat: filtered != null);
  }

  List<String> _boardSubtreeIds(String boardId, BoardCatalog catalog) {
    if (boardId.isEmpty) return catalog.intelligenceBoardIds;
    return <String>{
      boardId,
      for (final child in catalog.children(boardId)) child.id,
    }.toList(growable: false);
  }

  Future<void> _loadDateState(
    String dateKey, {
    String? boardId,
    required bool resetPreOpenSeen,
  }) async {
    final epoch = ++_loadEpoch;
    final activeBoardId = boardId ?? _selectedBoardId;
    final repo = ref.read(forumRepositoryProvider);
    final store = ref.read(livingArtifactStoreProvider);
    final catalog = ref.read(boardCatalogProvider);
    final visibleRoots = ref.read(visibleRootBoardsProvider);
    final loaded = await _loadDailyWithLegacyCompat(
      store,
      dateKey,
      activeBoardId,
      catalog,
    );
    final daily = loaded.artifact;
    final isLegacyCompat = loaded.isLegacyCompat;
    final isToday = dateKey == _dates.first;

    // Compute per-board unseen indicator dots for today.
    final unseenByBoard = <String, bool>{};
    for (final b in visibleRoots) {
      final art = (isToday && b.id == activeBoardId)
          ? daily
          : await store.loadDaily(_siteId, _dates.first, boardId: b.id);
      unseenByBoard[b.id] = art?.payload.catchup?.hasUnseenEditions ?? false;
    }
    final todayUnseen = unseenByBoard[activeBoardId] ?? false;

    final catchup = daily?.payload.catchup;
    final preOpenSeen = resetPreOpenSeen
        ? (catchup?.seenUpToMs ?? 0)
        : _preOpenSeenUpToMs;

    // Zero-network local count for today's catchup bar scoped strictly to this board.
    var localCount = 0;
    if (isToday) {
      final win = computeCatchupWindow(
        nowLocal: widget.clock().toLocal(),
        lastEditionToMs: catchup?.lastEditionToMs,
      );
      localCount = await repo.countLocalActiveThreadsInWindow(
        boardIds: _boardSubtreeIds(activeBoardId, catalog),
        fromMs: win.fromMs,
        toMs: win.toMs,
      );
    }

    // Zero-network local stats for past day scoped strictly to this board subtree.
    var pastStats = const PastDayLocalStats(
      footprints: <AgentDailyFootprintDetail>[],
      afterActivityCount: 0,
      sameBoardActiveCount: 0,
    );
    if (!isToday) {
      final targetRoot = activeBoardId.isEmpty
          ? ''
          : catalog.rootOf(activeBoardId);
      final readRows = await repo.loadDailyReads(dateKey);
      final footprints = <AgentDailyFootprintDetail>[];
      final boardIds = <String>{};
      final readTids = <String>{};
      var afterActive = 0;
      for (final row in readRows) {
        final meta = await repo.cachedThread(row.threadId);
        final bid = meta?.boardId ?? '';
        if (targetRoot.isNotEmpty &&
            (bid.isEmpty || catalog.rootOf(bid) != targetRoot)) {
          continue;
        }
        if (bid.isNotEmpty) boardIds.add(bid);
        readTids.add(row.threadId);
        if (meta != null &&
            row.lastReplyCountSeen != null &&
            meta.replyCount > row.lastReplyCountSeen!) {
          afterActive++;
        }
        footprints.add(
          AgentDailyFootprintDetail(
            threadId: row.threadId,
            boardId: bid,
            title: meta?.title ?? '主题 #${row.threadId}',
            firstOpenedAtMs: row.firstOpenedAtMs,
            lastOpenedAtMs: row.lastOpenedAtMs,
            lastReplyCountSeen: row.lastReplyCountSeen,
            lastReadPostId: row.lastReadPostId,
            currentReplyCount: meta?.replyCount,
          ),
        );
      }
      footprints.sort((a, b) => a.firstOpenedAtMs.compareTo(b.firstOpenedAtMs));
      var sameBoardCount = 0;
      if (boardIds.isNotEmpty) {
        final dayWin = dayWindowMsForDateKey(dateKey);
        final queryIds = _boardSubtreeIds(activeBoardId, catalog);
        final activeInBoards = await repo.loadThreadsActiveInWindow(
          boardIds: queryIds,
          fromMs: dayWin.startMs,
          toMs: dayWin.endMs,
        );
        sameBoardCount = activeInBoards
            .where((t) => !readTids.contains(t.id))
            .length;
      }
      pastStats = PastDayLocalStats(
        footprints: footprints,
        afterActivityCount: afterActive,
        sameBoardActiveCount: sameBoardCount,
      );
    }

    // Zero-network staleness (+N floors) & invalidation checks for displayed cards.
    final maxFloorByTid = <String, int>{};
    final invalidated = <String>{};
    if (catchup != null) {
      final allCards = <CatchupCard>[
        for (final ed in catchup.editions) ...ed.cards,
      ];
      final checkedTids = <String>{};
      for (final card in allCards) {
        if (checkedTids.add(card.threadId)) {
          final meta = await repo.cachedThread(card.threadId);
          if (meta != null) {
            maxFloorByTid[card.threadId] = meta.replyCount + 1;
          }
        }
        if (card.status == 'ok' && card.floorContentHashes.isNotEmpty) {
          final posts = await repo.loadCachedThreadPosts(
            card.threadId,
            includeDeleted: true,
          );
          if (posts.isNotEmpty) {
            final resolved = resolvePostFloors(posts, includeDeleted: true);
            final currentMap = <int, ({String contentHash, bool isDeleted})>{
              for (final e in resolved)
                e.floor: (
                  contentHash: e.post.contentHash,
                  isDeleted: e.post.isDeleted,
                ),
            };
            if (isCardInvalidated(card, currentMap)) {
              invalidated.add(card.id);
            }
          }
        }
      }
    }

    if (!mounted || epoch != _loadEpoch) return;

    final hasFootprint = pastStats.footprints.isNotEmpty;
    final hasEditions = (catchup?.editions.isNotEmpty ?? false);

    setState(() {
      _dailyArtifact = daily;
      _showingLegacyCompat = isLegacyCompat;
      _loadedDateKey = dateKey;
      _loadedBoardId = activeBoardId;
      _preOpenSeenUpToMs = preOpenSeen;
      _localActiveCount = localCount;
      _pastDayLocalStats = pastStats;
      _todayHasUnseen = todayUnseen;
      _boardHasUnseenToday
        ..clear()
        ..addAll(unseenByBoard);
      _currentMaxFloorByTid
        ..clear()
        ..addAll(maxFloorByTid);
      _invalidatedCardIds
        ..clear()
        ..addAll(invalidated);
      if (!isToday) {
        _pastDayTab = hasFootprint
            ? _PastDayTab.recap
            : (hasEditions ? _PastDayTab.catchup : _PastDayTab.recap);
      }
    });

    // Decision D2: advance `seenUpToMs` ONLY after this page actually displays
    // an unseen edition (`toMs > seenUpToMs`) of a native per-board artifact.
    final latestToMs = catchup?.lastEditionToMs;
    if (isToday &&
        latestToMs != null &&
        latestToMs > (catchup?.seenUpToMs ?? 0)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            _selectedDate != dateKey ||
            _selectedBoardId != activeBoardId) {
          return;
        }
        unawaited(
          _advanceSeenCursor(
            dateKey,
            isLegacyCompat ? '' : activeBoardId,
            latestToMs,
          ),
        );
      });
    }
  }

  Future<void> _advanceSeenCursor(
    String dateKey,
    String boardId,
    int toMs,
  ) async {
    final updated = await ref
        .read(aiTaskOrchestratorProvider.notifier)
        .markDailySeenUpTo(
          dateKey,
          toMs,
          boardId: boardId.isEmpty ? null : boardId,
        );
    if (!mounted || updated == null) return;
    final displayBoardId = _selectedBoardId;
    if (_selectedDate == dateKey &&
        (boardId.isEmpty || displayBoardId == boardId)) {
      final stillUnseen = updated.payload.catchup?.hasUnseenEditions ?? false;
      final displayArtifact = boardId.isEmpty && displayBoardId.isNotEmpty
          ? (updated.filterLegacyDailyForBoard(
                  displayBoardId,
                  ref.read(boardCatalogProvider),
                ) ??
                updated)
          : updated;
      setState(() {
        _dailyArtifact = displayArtifact;
        _todayHasUnseen = stillUnseen;
        if (displayBoardId.isNotEmpty) {
          _boardHasUnseenToday[displayBoardId] = stillUnseen;
        }
      });
    }
  }

  Future<void> _selectDate(String dateKey) async {
    ref.read(selectedHubDateProvider.notifier).set(dateKey);
    _focusedCardId = null;
    _localNotice = null;
    if (_compactChromeCollapsed) {
      setState(() => _compactChromeCollapsed = false);
    }
    _lastScrollOffset = 0;
    if (_bodyScrollController.hasClients) {
      _bodyScrollController.jumpTo(0);
    }
    _syncViewContext();
    await _loadDateState(
      dateKey,
      boardId: _selectedBoardId,
      resetPreOpenSeen: true,
    );
  }

  Future<void> _selectBoard(String boardId) async {
    if (boardId == _selectedBoardId && _loadedBoardId == boardId) return;
    unawaited(HapticFeedback.selectionClick());
    ref.read(selectedHubBoardIdProvider.notifier).set(boardId);
    _focusedCardId = null;
    _localNotice = null;
    if (_compactChromeCollapsed) {
      setState(() => _compactChromeCollapsed = false);
    }
    _lastScrollOffset = 0;
    if (_bodyScrollController.hasClients) {
      _bodyScrollController.jumpTo(0);
    }
    _syncViewContext();
    await _reloadFootprintDatesForBoard(boardId);
    if (!mounted) return;
    await _loadDateState(
      _selectedDate,
      boardId: boardId,
      resetPreOpenSeen: true,
    );
  }

  // ── Actions ───────────────────────────────────────────────────────────────

  Future<void> _triggerDailyRun() async {
    final targetDate = _selectedDate;
    final targetBoardId = _selectedBoardId;
    final isToday = _isToday;
    final res = ref
        .read(aiTaskOrchestratorProvider.notifier)
        .startDailyRun(
          dateKey: targetDate,
          isToday: isToday,
          boardId: targetBoardId.isEmpty ? null : targetBoardId,
          providerBuilder: widget.providerBuilder,
        );
    if (res.status == AiTaskStartStatus.unconfigured ||
        res.status == AiTaskStartStatus.concurrencyFull) {
      setState(() => _localNotice = res.message);
    } else {
      setState(() => _localNotice = null);
    }
  }

  Future<void> _toggleCardDismissed(CatchupCard card) async {
    final boardId = _showingLegacyCompat
        ? null
        : (_selectedBoardId.isEmpty ? null : _selectedBoardId);
    final updated = await ref
        .read(aiTaskOrchestratorProvider.notifier)
        .toggleCardDismissed(_selectedDate, card.id, boardId: boardId);
    if (!mounted || updated == null) return;
    setState(() {
      _dailyArtifact = _showingLegacyCompat
          ? updated.filterLegacyDailyForBoard(
                  _selectedBoardId,
                  ref.read(boardCatalogProvider),
                ) ??
                updated
          : updated;
    });
  }

  Future<void> _regenerateCard(CatchupEdition edition, CatchupCard card) async {
    if (_regeneratingCardIds.contains(card.id)) return;
    final boardId = _showingLegacyCompat
        ? null
        : (_selectedBoardId.isEmpty ? null : _selectedBoardId);
    setState(() {
      _regeneratingCardIds.add(card.id);
      _localNotice = null;
    });
    try {
      final updated = await ref
          .read(aiTaskOrchestratorProvider.notifier)
          .regenerateCatchupCard(
            dateKey: _selectedDate,
            editionId: edition.id,
            cardId: card.id,
            boardId: boardId,
            providerBuilder: widget.providerBuilder,
          );
      if (!mounted) return;
      setState(() {
        _dailyArtifact = _showingLegacyCompat
            ? updated.filterLegacyDailyForBoard(
                    _selectedBoardId,
                    ref.read(boardCatalogProvider),
                  ) ??
                  updated
            : updated;
        _invalidatedCardIds.remove(card.id);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _localNotice = DiagnosticText.redact(e.toString()));
    } finally {
      if (mounted) {
        setState(() => _regeneratingCardIds.remove(card.id));
      }
    }
  }

  Future<void> _discardPartialEdition(String editionId) async {
    final boardId = _showingLegacyCompat
        ? null
        : (_selectedBoardId.isEmpty ? null : _selectedBoardId);
    final updated = await ref
        .read(aiTaskOrchestratorProvider.notifier)
        .discardCatchupEdition(_selectedDate, editionId, boardId: boardId);
    if (!mounted) return;
    setState(() => _dailyArtifact = updated);
    await _loadDateState(
      _selectedDate,
      boardId: _selectedBoardId,
      resetPreOpenSeen: false,
    );
  }

  void _jumpToCardFloor(CatchupCard card, int floor, String? postId) {
    _peekDailyThread(
      card.threadId,
      title: card.title,
      boardId: card.boardId,
      floor: floor,
      postId: postId,
      sourceLabel: '追平卡 #$floor',
    );
  }

  void _peekDailyThread(
    String threadId, {
    String? title,
    String? boardId,
    int? floor,
    String? postId,
    String sourceLabel = 'AI 日报',
  }) {
    unawaited(HapticFeedback.selectionClick());
    unawaited(
      _openDailyThreadPeek(
        threadId,
        title: title,
        boardId: boardId,
        floor: floor,
        postId: postId,
        sourceLabel: sourceLabel,
      ),
    );
  }

  Future<void> _openDailyThreadPeek(
    String threadId, {
    String? title,
    String? boardId,
    int? floor,
    String? postId,
    String sourceLabel = 'AI 日报',
  }) async {
    final cleanPostId = postId?.trim().isNotEmpty == true
        ? postId!.trim()
        : null;
    final uri = ref
        .read(forumAdapterProvider)
        .threadWebUri(threadId, postId: cleanPostId);
    final target = ThreadLinkTarget(
      threadId: threadId,
      canonicalUri: uri,
      postId: cleanPostId,
    );
    CachedThreadLinkMeta? realMeta;
    try {
      final map = await ref
          .read(forumRepositoryProvider)
          .loadCachedThreadLinkMetas(<String>[threadId]);
      realMeta = map[threadId];
    } catch (_) {}
    if (!mounted) return;
    final container = ProviderScope.containerOf(context, listen: false);
    await showThreadPeekSheet(
      context,
      target: target,
      sourceLabel: floor != null ? '$sourceLabel · #$floor' : sourceLabel,
      cachedMeta: realMeta,
      onOpenNestedUrl: (sheetCtx, url, dismissPeek) async {
        final resolved = resolveActiveForumLinkFromContainer(
          container,
          url,
          allowEmbeddedUrl: true,
        );
        if (resolved == null) return;
        dismissPeek();
        if (!mounted) return;
        await openResolvedForumLinkWithContainer(
          context,
          container,
          resolved,
          mode: ForumLinkOpenMode.peek,
          sourceLabel: '日报速览',
          onOpenThreadOverride: (selection) {
            widget.onOpenThread(
              ThreadSelection(
                threadId: selection.threadId,
                locator: selection.locator,
                initialTitle: selection.initialTitle,
                boardId: selection.boardId,
                replyCount: selection.replyCount,
                filterAuthorId: selection.filterAuthorId,
                returnToDaily: true,
                spotlightOnEnter: selection.spotlightOnEnter,
                spotlightIsAi: false,
              ),
            );
          },
        );
      },
      onEnterFullThread: (selection) {
        final isOriginalThread = selection.threadId == threadId;
        widget.onOpenThread(
          ThreadSelection(
            threadId: selection.threadId,
            locator: selection.locator,
            initialTitle:
                selection.initialTitle ?? (isOriginalThread ? title : null),
            boardId: selection.boardId ?? (isOriginalThread ? boardId : null),
            replyCount: selection.replyCount,
            filterAuthorId: selection.filterAuthorId,
            returnToDaily: true,
            spotlightOnEnter: selection.spotlightOnEnter,
            spotlightIsAi: false,
          ),
        );
      },
    );
  }

  Future<String?> _previewFloorText(
    String threadId,
    int floor,
    String? postId,
  ) async {
    final repo = ref.read(forumRepositoryProvider);
    final posts = await repo.loadCachedThreadPosts(threadId);
    if (posts.isEmpty) return null;
    final resolved = resolvePostFloors(posts);
    for (final e in resolved) {
      if ((postId != null && e.post.id == postId) || e.floor == floor) {
        return '${e.post.authorName} · #${e.floor}\n${extractOwnPlainText(e.post)}';
      }
    }
    return null;
  }

  void _openGlobalAiSearch() {
    unawaited(HapticFeedback.selectionClick());
    final bid = _selectedBoardId;
    ref
        .read(globalSearchLauncherProvider)
        .openSearch
        ?.call(startInAi: true, boardId: bid.isEmpty ? null : bid);
  }

  void _openOutputLimitSettings() {
    unawaited(AiEngineSettingsPage.openAtOutputLimit(context));
  }

  void _openRunInspector(String runId) {
    unawaited(
      showAiRunTraceInspectorSheet(
        context,
        debugHub: ref.read(appDependenciesProvider).debugHub,
        runId: runId,
      ),
    );
  }

  void _openReaderMemorySheet() {
    unawaited(HapticFeedback.selectionClick());
    unawaited(
      showReaderMemorySheet(context, providerBuilder: widget.providerBuilder),
    );
  }

  Future<void> _resolveDreamProposal(String proposalId, bool accept) {
    if (_resolvingDreamProposalIds.contains(proposalId)) {
      return Future<void>.value();
    }
    _resolvingDreamProposalIds.add(proposalId);
    final op = _dreamMutationQueue.then((_) async {
      try {
        final currentArtifact = _dailyArtifact;
        if (currentArtifact == null) return;
        final store = ref.read(livingArtifactStoreProvider);
        final rawArtifact = await store.load(_siteId, currentArtifact.id);
        final base = rawArtifact ?? currentArtifact;
        final catchup = base.payload.catchup;
        final recap = catchup?.recap;
        if (catchup == null || recap == null) return;
        final nowMs = widget.clock().toUtc().millisecondsSinceEpoch;

        MemoryDreamProposal? target;
        final updatedProposals = <MemoryDreamProposal>[
          for (final p in recap.dreamProposals)
            if (p.id == proposalId && p.isPending)
              () {
                target = p;
                return p.copyWith(status: accept ? 'accepted' : 'dismissed');
              }()
            else
              p,
        ];
        if (target == null) return;

        if (accept) {
          final memArt = await store.load(
            _siteId,
            ReaderMemoryProfile.artifactId,
          );
          final prev =
              memArt?.payload.readerMemory ?? const ReaderMemoryProfile();
          final nextProfile = prev.applyProposal(target!, nowMs: nowMs);
          await store.save(
            LivingArtifact(
              siteId: _siteId,
              id: ReaderMemoryProfile.artifactId,
              kind: LivingArtifactKind.readerMemory,
              title: '阅读记忆档案',
              brief: nextProfile.summaryLine,
              payload: (memArt?.payload ?? const LivingArtifactPayload())
                  .copyWith(readerMemory: nextProfile),
              createdAtMs: memArt?.createdAtMs ?? nowMs,
              updatedAtMs: nowMs,
            ),
          );
        }

        final updatedRaw = base.copyWith(
          payload: base.payload.copyWith(
            catchup: catchup.copyWith(
              recap: recap.copyWith(dreamProposals: updatedProposals),
            ),
          ),
          updatedAtMs: nowMs,
        );
        await store.save(updatedRaw);
        if (!mounted) return;
        final displayArtifact =
            _showingLegacyCompat && _selectedBoardId.isNotEmpty
            ? (updatedRaw.filterLegacyDailyForBoard(
                    _selectedBoardId,
                    ref.read(boardCatalogProvider),
                  ) ??
                  updatedRaw)
            : updatedRaw;
        setState(() => _dailyArtifact = displayArtifact);
      } finally {
        _resolvingDreamProposalIds.remove(proposalId);
      }
    });
    _dreamMutationQueue = op.catchError((_) {});
    return op;
  }

  void _openRailSheet(
    CatchupEdition? latestEdition,
    DayRecap? recap, {
    bool preferRecap = false,
  }) {
    final catalog = ref.read(boardCatalogProvider);
    final devMode = ref.read(debugVisibleProvider);
    unawaited(
      showEditorialAdaptiveSheet<void>(
        context: context,
        builder: (ctx, isDialog) {
          final maxH = math.min(440.0, MediaQuery.sizeOf(ctx).height * 0.65);
          return EditorialSheetContainer(
            isDialog: isDialog,
            title: '本期依据',
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxH),
              child: DailyRailPanel(
                latestEdition: latestEdition,
                recap: recap,
                preferRecap: preferRecap,
                inSheet: true,
                boardLabel: catalog.label,
                developerMode: devMode,
                onInspectRunId: _openRunInspector,
              ),
            ),
          );
        },
      ),
    );
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final catalog = ref.watch(boardCatalogProvider);
    final visibleRoots = ref.watch(visibleRootBoardsProvider);
    final devMode = ref.watch(debugVisibleProvider);

    final selectedDateRaw = ref.watch(selectedHubDateProvider);
    final selectedDate = _dates.contains(selectedDateRaw)
        ? selectedDateRaw
        : _dates.first;
    final selectedBoardRaw = ref.watch(selectedHubBoardIdProvider);
    final selectedBoardId = visibleRoots.any((b) => b.id == selectedBoardRaw)
        ? selectedBoardRaw
        : (visibleRoots.firstOrNull?.id ?? '');
    final isToday = selectedDate == _dates.first;

    if ((_loadedDateKey != null && _loadedDateKey != selectedDate) ||
        (_loadedBoardId != null && _loadedBoardId != selectedBoardId)) {
      final boardChanged = _loadedBoardId != selectedBoardId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_loadedDateKey != selectedDate ||
            _loadedBoardId != selectedBoardId) {
          unawaited(() async {
            if (boardChanged) {
              await _reloadFootprintDatesForBoard(selectedBoardId);
            }
            if (!mounted) return;
            await _loadDateState(
              selectedDate,
              boardId: selectedBoardId,
              resetPreOpenSeen: true,
            );
          }());
        }
      });
    }

    final orchestratorState = ref.watch(aiTaskOrchestratorProvider);
    final scopedDailyTaskId = AiTaskOrchestrator.dailyKey(
      selectedDate,
      boardId: selectedBoardId.isEmpty ? null : selectedBoardId,
    );
    final legacyDailyTaskId = AiTaskOrchestrator.dailyKey(selectedDate);
    final scopedDailyTask = orchestratorState.tasks[scopedDailyTaskId];
    final dailyTaskId = scopedDailyTask != null
        ? scopedDailyTaskId
        : (orchestratorState.tasks[legacyDailyTaskId] != null
              ? legacyDailyTaskId
              : scopedDailyTaskId);
    final dailyTask = orchestratorState.tasks[dailyTaskId];
    final running = dailyTask?.isRunning ?? false;

    // Reload from store whenever this date+board task finishes OR updates its saved
    // resultArtifact (including Stage 2 cancel -> partial edition saved).
    ref.listen<AiManagedTask?>(
      aiTaskOrchestratorProvider.select(
        (s) => s.tasks[scopedDailyTaskId] ?? s.tasks[legacyDailyTaskId],
      ),
      (prev, next) {
        if (!mounted || next == null) return;
        final finishedNormally =
            prev?.isRunning == true && !next.isRunning && !next.isCancelled;
        final artifactUpdated =
            next.resultArtifact != null &&
            !identical(prev?.resultArtifact, next.resultArtifact);
        if (finishedNormally || artifactUpdated) {
          unawaited(
            _loadDateState(
              selectedDate,
              boardId: selectedBoardId,
              resetPreOpenSeen: false,
            ),
          );
        }
      },
    );
    final aiSearchTask =
        orchestratorState.tasks[AiTaskOrchestrator.globalQaKey];
    final catchup = _dailyArtifact?.payload.catchup;
    final editions = catchup?.editions ?? const <CatchupEdition>[];
    final latestEdition = editions.isNotEmpty ? editions.last : null;
    final dayRecap = catchup?.recap;
    final showBoardTabs = visibleRoots.length >= 2;
    final effectiveLastEditionToMs = catchup?.lastEditionToMs;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final isExpanded = width >= 1200;
        final isCompact = width < 760;

        return ColoredBox(
          color: tokens.bgCanvas,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _buildMasthead(
                tokens,
                type,
                isCompact: isCompact,
                isExpanded: isExpanded,
                hairlinePhase: running
                    ? mapAiRunPhase(
                        dailyTask?.ledger?.phase ?? AiRunPhase.tooling,
                      )
                    : switch (dailyTask?.status) {
                        AiTaskStatus.completed =>
                          EditorialAiProgressPhase.completed,
                        AiTaskStatus.failed => EditorialAiProgressPhase.failed,
                        AiTaskStatus.cancelled =>
                          EditorialAiProgressPhase.cancelled,
                        _ => EditorialAiProgressPhase.idle,
                      },
                aiSearchRunning: aiSearchTask?.isRunning ?? false,
                aiSearchUnread: aiSearchTask?.unreadCompleted ?? false,
                latestEdition: latestEdition,
                recap: dayRecap,
              ),
              if (showBoardTabs)
                _buildBoardEyebrowStrip(
                  tokens,
                  type,
                  roots: visibleRoots,
                  selectedBoardId: selectedBoardId,
                  orchestratorState: orchestratorState,
                  selectedDate: selectedDate,
                ),
              if (isCompact)
                AnimatedSize(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: (_compactChromeCollapsed && !running)
                      ? const SizedBox.shrink()
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            _buildDateRuler(
                              tokens,
                              type,
                              selectedDate: selectedDate,
                            ),
                            if (isToday)
                              _buildStickyCompactCatchupBar(
                                tokens,
                                type,
                                running: running,
                                dailyTask: dailyTask,
                                lastEditionToMs: effectiveLastEditionToMs,
                                dailyTaskId: dailyTaskId,
                              ),
                          ],
                        ),
                )
              else
                _buildDateRuler(tokens, type, selectedDate: selectedDate),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Expanded(
                      child: NotificationListener<ScrollNotification>(
                        onNotification: isCompact
                            ? _handleBodyScrollNotification
                            : null,
                        child: SingleChildScrollView(
                          controller: _bodyScrollController,
                          padding: EdgeInsets.fromLTRB(
                            isCompact ? 12 : 20,
                            14,
                            isCompact ? 12 : 20,
                            isCompact ? 88 : 32,
                          ),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: isCompact ? double.infinity : 680.0,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  _buildErrorBanners(tokens, type, dailyTask),
                                  if (isToday)
                                    DailyTodayView(
                                      key: ValueKey<String>(
                                        'daily_today_${selectedDate}_$selectedBoardId',
                                      ),
                                      editions: editions,
                                      dismissedCardIds:
                                          catchup?.dismissedCardIds ??
                                          const <String>{},
                                      preOpenSeenUpToMs: _preOpenSeenUpToMs,
                                      localActiveCount: _localActiveCount,
                                      lastEditionToMs: effectiveLastEditionToMs,
                                      showCatchupBar: true,
                                      stickyCatchupBarExternallyRendered:
                                          isCompact,
                                      running: running,
                                      stageProgress: dailyTask?.stageProgress,
                                      stepLedger: dailyTask?.ledger,
                                      elapsedMs: dailyTask == null
                                          ? 0
                                          : dailyTask.liveElapsedMs(
                                              DateTime.now()
                                                  .toUtc()
                                                  .millisecondsSinceEpoch,
                                            ),
                                      streamingEdition:
                                          dailyTask?.streamingCatchupEdition,
                                      legacyEntries:
                                          _dailyArtifact
                                              ?.payload
                                              .timelineEntries ??
                                          const <TimelineDeltaEntry>[],
                                      focusedCardId: _focusedCardId,
                                      developerMode: devMode,
                                      currentMaxFloorByTid:
                                          _currentMaxFloorByTid,
                                      invalidatedCardIds: _invalidatedCardIds,
                                      regeneratingCardIds: _regeneratingCardIds,
                                      boardLabel: catalog.label,
                                      onTriggerCatchup: _triggerDailyRun,
                                      onStopCatchup: () => ref
                                          .read(
                                            aiTaskOrchestratorProvider.notifier,
                                          )
                                          .cancel(dailyTaskId),
                                      onSkipTool: (tool) => ref
                                          .read(
                                            aiTaskOrchestratorProvider.notifier,
                                          )
                                          .requestSkipTool(dailyTaskId, tool),
                                      onDiscardPartialEdition:
                                          _discardPartialEdition,
                                      onJumpFloor: _jumpToCardFloor,
                                      onOpenThread: (tid, title, bid) =>
                                          _peekDailyThread(
                                            tid,
                                            title: title,
                                            boardId: bid,
                                            sourceLabel: '今日追平',
                                          ),
                                      onOpenThreadFloor:
                                          (tid, title, bid, floor, pid) =>
                                              _peekDailyThread(
                                                tid,
                                                title: title,
                                                boardId: bid,
                                                floor: floor,
                                                postId: pid,
                                                sourceLabel: '今日追平',
                                              ),
                                      onToggleDismiss: _toggleCardDismissed,
                                      onRegenerateCard: (card) {
                                        final owner = editions
                                            .where(
                                              (ed) => ed.cards.any(
                                                (c) => c.id == card.id,
                                              ),
                                            )
                                            .firstOrNull;
                                        if (owner != null) {
                                          unawaited(
                                            _regenerateCard(owner, card),
                                          );
                                        }
                                      },
                                      onPreviewFloor: _previewFloorText,
                                      onInspectRunId: _openRunInspector,
                                    )
                                  else
                                    _buildPastDayBody(
                                      tokens,
                                      type,
                                      dateKey: selectedDate,
                                      editions: editions,
                                      recap: dayRecap,
                                      running: running,
                                      dailyTask: dailyTask,
                                      dailyTaskId: dailyTaskId,
                                      devMode: devMode,
                                      catalog: catalog,
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (isExpanded)
                      DailyRailPanel(
                        latestEdition: latestEdition,
                        recap: dayRecap,
                        preferRecap:
                            !isToday && _pastDayTab == _PastDayTab.recap,
                        boardLabel: catalog.label,
                        developerMode: devMode,
                        onInspectRunId: _openRunInspector,
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildStickyCompactCatchupBar(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required bool running,
    required AiManagedTask? dailyTask,
    required int? lastEditionToMs,
    required String dailyTaskId,
  }) {
    String hm(int ms) {
      final dt = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
      return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    }

    final stageProgress = dailyTask?.stageProgress;
    final snap = dailyTask?.ledger;
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final liveSteps = snap != null && snap.steps.isNotEmpty
        ? mapAiStepEntries(snap.steps)
        : <EditorialLiveStep>[
            EditorialLiveStep(
              id: 'stage_${stageProgress?.stepIndex ?? 1}',
              title: stageProgress?.title ?? '正在同步版块',
              detail: stageProgress?.detail ?? '准备追平窗口…',
              status: EditorialStepStatus.running,
            ),
          ];

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: running
          ? EditorialLiveStepLedger(
              key: const Key('daily_catchup_progress_card'),
              phase: snap != null
                  ? mapAiRunPhase(snap.phase)
                  : EditorialAiProgressPhase.tooling,
              headline: snap?.headline?.trim().isNotEmpty == true
                  ? snap!.headline!
                  : (stageProgress?.title ?? '正在同步版块'),
              steps: liveSteps,
              elapsedMs: dailyTask?.liveElapsedMs(nowMs) ?? 0,
              effortLabel: snap?.effortLabel,
              onSkipTool: (tool) => ref
                  .read(aiTaskOrchestratorProvider.notifier)
                  .requestSkipTool(dailyTaskId, tool),
              onStop: () => ref
                  .read(aiTaskOrchestratorProvider.notifier)
                  .cancel(dailyTaskId),
            )
          : Row(
              key: const Key('daily_catchup_bar'),
              children: <Widget>[
                Expanded(
                  child: Text(
                    _formatCatchupBarSubtitle(
                      lastEditionToMs: lastEditionToMs,
                      localActiveCount: _localActiveCount,
                      hm: hm,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: type.uiLabel.copyWith(
                      fontSize: 12.5,
                      color: tokens.inkSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                EditorialButton(
                  key: const Key('daily_catchup_trigger_btn'),
                  label: '追平',
                  icon: FLucideIcons.sparkles,
                  variant: EditorialButtonVariant.ai,
                  compact: true,
                  onPressed: _triggerDailyRun,
                ),
              ],
            ),
    );
  }

  String _formatCatchupBarSubtitle({
    required int? lastEditionToMs,
    required int localActiveCount,
    required String Function(int ms) hm,
  }) {
    if (lastEditionToMs == null) {
      return localActiveCount > 0
          ? '自今天 00:00 · 本地已知 $localActiveCount 帖有新回复'
          : '自今天 00:00 · 点击同步最新回复';
    }
    final nowMs = widget.clock().toUtc().millisecondsSinceEpoch;
    final justCaughtUp =
        nowMs >= lastEditionToMs && nowMs - lastEditionToMs < 60000;
    if (localActiveCount > 0) {
      return '自 ${hm(lastEditionToMs)} 上次追平 · 本地已知 $localActiveCount 帖有新回复';
    }
    if (justCaughtUp) {
      return '已是最新（${hm(lastEditionToMs)}）';
    }
    return '自 ${hm(lastEditionToMs)} 上次追平 · 点击同步最新回复';
  }

  Widget _buildMasthead(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required bool isCompact,
    required bool isExpanded,
    required EditorialAiProgressPhase hairlinePhase,
    required bool aiSearchRunning,
    required bool aiSearchUnread,
    required CatchupEdition? latestEdition,
    required DayRecap? recap,
  }) {
    return SafeArea(
      bottom: false,
      child: Stack(
        children: <Widget>[
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: isCompact ? 12 : 16,
              vertical: isCompact ? 8 : 10,
            ),
            decoration: BoxDecoration(
              color: tokens.bgSurface,
              border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
            ),
            child: isCompact
                ? Row(
                    children: <Widget>[
                      Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: tokens.accentAiSoft,
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rSm,
                          ),
                          border: Border.all(color: tokens.accentAiBorder),
                        ),
                        child: Icon(
                          FLucideIcons.sparkles,
                          size: 12,
                          color: tokens.accentAi,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          '✦ AI 日报',
                          key: const Key('hub_masthead_title'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type.sectionHeading.copyWith(fontSize: 15),
                        ),
                      ),
                      Tooltip(
                        message: '阅读记忆档案',
                        child: Material(
                          color: tokens.bgSubtle,
                          clipBehavior: Clip.antiAlias,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rSm,
                            ),
                            side: BorderSide(color: tokens.borderSubtle),
                          ),
                          child: InkWell(
                            key: const Key('hub_reader_memory_btn'),
                            onTap: _openReaderMemorySheet,
                            child: SizedBox(
                              width: 38,
                              height: 36,
                              child: Center(
                                child: Icon(
                                  FLucideIcons.bookMarked,
                                  size: 15,
                                  color: tokens.inkSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (latestEdition != null || recap != null) ...<Widget>[
                        Tooltip(
                          message: '本期依据',
                          child: Material(
                            color: tokens.bgSubtle,
                            clipBehavior: Clip.antiAlias,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rSm,
                              ),
                              side: BorderSide(color: tokens.borderSubtle),
                            ),
                            child: InkWell(
                              key: const Key('hub_rail_sheet_btn'),
                              onTap: () => _openRailSheet(
                                latestEdition,
                                recap,
                                preferRecap:
                                    !_isToday &&
                                    _pastDayTab == _PastDayTab.recap,
                              ),
                              child: SizedBox(
                                width: 38,
                                height: 36,
                                child: Center(
                                  child: Icon(
                                    FLucideIcons.fileText,
                                    size: 15,
                                    color: tokens.inkSecondary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      Builder(
                        builder: (btnCtx) {
                          final tightCompact =
                              MediaQuery.sizeOf(btnCtx).width < 360 ||
                              MediaQuery.textScalerOf(btnCtx).scale(1) > 1.25;
                          return Material(
                            color: tokens.accentAiSoft,
                            clipBehavior: Clip.antiAlias,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rSm,
                              ),
                              side: BorderSide(color: tokens.accentAiBorder),
                            ),
                            child: InkWell(
                              key: const Key('hub_goto_ai_search_btn'),
                              onTap: _openGlobalAiSearch,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minHeight: 36,
                                ),
                                child: Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: tightCompact ? 8 : 9,
                                    vertical: 6,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      if (aiSearchRunning ||
                                          aiSearchUnread) ...<Widget>[
                                        AiStatusBreathingDot(
                                          running: aiSearchRunning,
                                          size: 5.5,
                                        ),
                                        const SizedBox(width: 4),
                                      ] else ...<Widget>[
                                        Icon(
                                          FLucideIcons.sparkles,
                                          size: 12,
                                          color: tokens.accentAi,
                                        ),
                                        const SizedBox(width: 4),
                                      ],
                                      Text(
                                        tightCompact ? '搜索' : 'AI 搜索 ↗',
                                        style: type.uiLabel.copyWith(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: tokens.accentAi,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  )
                : Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Container(
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              color: tokens.accentAiSoft,
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rSm,
                              ),
                              border: Border.all(color: tokens.accentAiBorder),
                            ),
                            child: Icon(
                              FLucideIcons.sparkles,
                              size: 13,
                              color: tokens.accentAi,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '✦ AI 日报',
                            key: const Key('hub_masthead_title'),
                            style: type.sectionHeading.copyWith(fontSize: 15.5),
                          ),
                        ],
                      ),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          EditorialButton(
                            key: const Key('hub_reader_memory_btn'),
                            label: '阅读记忆',
                            icon: FLucideIcons.bookMarked,
                            compact: true,
                            variant: EditorialButtonVariant.subtle,
                            onPressed: _openReaderMemorySheet,
                          ),
                          if (!isExpanded &&
                              (latestEdition != null || recap != null))
                            EditorialButton(
                              key: const Key('hub_rail_sheet_btn'),
                              label: '本期依据',
                              icon: FLucideIcons.fileText,
                              compact: true,
                              variant: EditorialButtonVariant.subtle,
                              onPressed: () => _openRailSheet(
                                latestEdition,
                                recap,
                                preferRecap:
                                    !_isToday &&
                                    _pastDayTab == _PastDayTab.recap,
                              ),
                            ),
                          InkWell(
                            key: const Key('hub_goto_ai_search_btn'),
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rSm,
                            ),
                            onTap: _openGlobalAiSearch,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.accentAiSoft,
                                borderRadius: BorderRadius.circular(
                                  DejavuThemeTokens.rSm,
                                ),
                                border: Border.all(
                                  color: tokens.accentAiBorder,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  if (aiSearchRunning ||
                                      aiSearchUnread) ...<Widget>[
                                    AiStatusBreathingDot(
                                      running: aiSearchRunning,
                                      size: 5.5,
                                    ),
                                    const SizedBox(width: 5),
                                  ] else ...<Widget>[
                                    Icon(
                                      FLucideIcons.sparkles,
                                      size: 12.5,
                                      color: tokens.accentAi,
                                    ),
                                    const SizedBox(width: 5),
                                  ],
                                  Text(
                                    '✦ AI 搜索 ↗',
                                    style: type.uiLabel.copyWith(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: tokens.accentAi,
                                    ),
                                  ),
                                ],
                              ),
                            ),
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
    );
  }

  Widget _buildBoardEyebrowStrip(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required List<Board> roots,
    required String selectedBoardId,
    required AiOrchestratorState orchestratorState,
    required String selectedDate,
  }) {
    return Container(
      key: const Key('hub_board_eyebrow_tabs'),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: <Widget>[
            for (final (index, board) in roots.indexed) ...<Widget>[
              if (index > 0) const SizedBox(width: 20),
              () {
                final active = board.id == selectedBoardId;
                final task =
                    orchestratorState.tasks[AiTaskOrchestrator.dailyKey(
                      selectedDate,
                      boardId: board.id,
                    )];
                final boardRunning = task?.isRunning ?? false;
                final boardUnseen =
                    _isToday && (_boardHasUnseenToday[board.id] ?? false);
                return InkWell(
                  key: ValueKey<String>('hub_board_tab_${board.id}'),
                  onTap: () => unawaited(_selectBoard(board.id)),
                  child: Container(
                    padding: const EdgeInsets.only(top: 9, bottom: 8),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: active ? tokens.accentAi : Colors.transparent,
                          width: 2,
                        ),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          board.name,
                          style: type.uiLabel.copyWith(
                            fontSize: 13,
                            fontWeight: active
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: active ? tokens.inkPrimary : tokens.inkMuted,
                          ),
                        ),
                        if (boardRunning) ...<Widget>[
                          const SizedBox(width: 6),
                          AiStatusBreathingDot(
                            key: ValueKey<String>(
                              'hub_board_running_${board.id}',
                            ),
                            running: true,
                            size: 5.5,
                          ),
                        ] else if (boardUnseen) ...<Widget>[
                          const SizedBox(width: 6),
                          Container(
                            key: ValueKey<String>(
                              'hub_board_unseen_${board.id}',
                            ),
                            width: 5.5,
                            height: 5.5,
                            decoration: BoxDecoration(
                              color: tokens.accentAi,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDateRuler(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required String selectedDate,
  }) {
    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        itemCount: _dates.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (context, index) {
          final dateKey = _dates[index];
          final isToday = index == 0;
          final active = dateKey == selectedDate;
          final hasFp = !isToday && _datesWithFootprint.contains(dateKey);
          final label = isToday
              ? '今天'
              : dateKey.substring(5).replaceFirst('-', '/');
          return InkWell(
            key: Key('date_ruler_$dateKey'),
            onTap: () => unawaited(_selectDate(dateKey)),
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: active ? tokens.accentAiSoft : Colors.transparent,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
                border: Border.all(
                  color: active ? tokens.accentAiBorder : tokens.borderSubtle,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  // §8.1: Today's green dot signals "has unseen catchup editions"
                  if (isToday && _todayHasUnseen) ...<Widget>[
                    Container(
                      key: const Key('today_unseen_dot'),
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: tokens.semanticPositive,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                  ] else if (hasFp) ...<Widget>[
                    Container(
                      key: Key('footprint_dot_$dateKey'),
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(
                        color: tokens.accentPrimary,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                  ],
                  Text(
                    label,
                    style: type.metaMono.copyWith(
                      fontSize: 11.5,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      color: active ? tokens.accentAi : tokens.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildErrorBanners(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    AiManagedTask? task,
  ) {
    final banners = <Widget>[];
    if (_localNotice != null && _localNotice!.isNotEmpty) {
      banners.add(
        EditorialStatusBanner(
          tone: EditorialBannerTone.warn,
          message: _localNotice!,
          actionLabel: '配置 AI',
          onAction: widget.onOpenSettings,
        ),
      );
    }
    if (task != null && task.isFailed) {
      if (task.outputLimitError != null) {
        banners.add(
          EditorialStatusBanner(
            tone: EditorialBannerTone.warn,
            message:
                '模型输出达到单次上限（${task.outputLimitError!.limit} Token），已保留原有内容。',
            actionLabel: '调整输出上限',
            onAction: _openOutputLimitSettings,
          ),
        );
      } else if (task.budgetExceeded) {
        banners.add(
          EditorialStatusBanner(
            tone: EditorialBannerTone.warn,
            message: '已达到配置的 AI Token 预算上限，原有内容已保留。',
            actionLabel: '预算设置',
            onAction: widget.onOpenSettings,
          ),
        );
      } else if (task.errorText.isNotEmpty) {
        banners.add(
          EditorialStatusBanner(
            tone: EditorialBannerTone.danger,
            message: DiagnosticText.redact(task.errorText),
            actionLabel: '重试',
            onAction: _triggerDailyRun,
          ),
        );
      }
    }
    if (banners.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (var i = 0; i < banners.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: 8),
            banners[i],
          ],
        ],
      ),
    );
  }

  Widget _buildPastDayBody(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required String dateKey,
    required List<CatchupEdition> editions,
    required DayRecap? recap,
    required bool running,
    required AiManagedTask? dailyTask,
    required String dailyTaskId,
    required bool devMode,
    required BoardCatalog catalog,
  }) {
    final hasFootprint = _pastDayLocalStats.footprints.isNotEmpty;
    final hasEditions = editions.isNotEmpty;
    final legacyEntries =
        _dailyArtifact?.payload.timelineEntries ?? const <TimelineDeltaEntry>[];

    if (!running && !hasFootprint && !hasEditions && legacyEntries.isEmpty) {
      return const EditorialEmptyState(
        key: Key('past_day_empty_state'),
        icon: FLucideIcons.bookOpen,
        title: '这天没有阅读足迹，也没有追平记录',
        subtitle: '你可以切换到其他有阅读足迹或追平记录的日期查看。',
      );
    }

    // No footprint, only catchup editions -> show editions directly (no Recap tab, §8.3)
    if (!running && !hasFootprint) {
      return DailyTodayView(
        key: ValueKey<String>('daily_past_only_${dateKey}_$_selectedBoardId'),
        editions: editions,
        dismissedCardIds:
            _dailyArtifact?.payload.catchup?.dismissedCardIds ??
            const <String>{},
        preOpenSeenUpToMs: 0,
        localActiveCount: 0,
        lastEditionToMs: null,
        showCatchupBar: false,
        running: false,
        stageProgress: null,
        streamingEdition: null,
        legacyEntries: legacyEntries,
        focusedCardId: _focusedCardId,
        developerMode: devMode,
        currentMaxFloorByTid: _currentMaxFloorByTid,
        invalidatedCardIds: _invalidatedCardIds,
        regeneratingCardIds: _regeneratingCardIds,
        boardLabel: catalog.label,
        onTriggerCatchup: () {},
        onStopCatchup: () {},
        onDiscardPartialEdition: _discardPartialEdition,
        onJumpFloor: _jumpToCardFloor,
        onOpenThread: (tid, title, bid) => _peekDailyThread(
          tid,
          title: title,
          boardId: bid,
          sourceLabel: '历史追平',
        ),
        onOpenThreadFloor: (tid, title, bid, floor, pid) => _peekDailyThread(
          tid,
          title: title,
          boardId: bid,
          floor: floor,
          postId: pid,
          sourceLabel: '历史追平',
        ),
        onToggleDismiss: _toggleCardDismissed,
        onRegenerateCard: null,
        onPreviewFloor: _previewFloorText,
        onInspectRunId: _openRunInspector,
      );
    }

    // Has footprint: underline eyebrow tabs (hide "当天追平" tab when no editions, §8.3)
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (hasEditions) ...<Widget>[
          _PastDayEyebrowTabs(
            selected: _pastDayTab,
            editionCount: editions.length,
            onSelect: (t) => setState(() => _pastDayTab = t),
          ),
          const SizedBox(height: 14),
        ],
        if (_pastDayTab == _PastDayTab.recap || !hasEditions)
          DailyRecapView(
            dateKey: dateKey,
            recap: recap,
            localStats: _pastDayLocalStats,
            running: running,
            stageProgress: dailyTask?.stageProgress,
            stepLedger: dailyTask?.ledger,
            elapsedMs: dailyTask == null
                ? 0
                : dailyTask.liveElapsedMs(
                    DateTime.now().toUtc().millisecondsSinceEpoch,
                  ),
            boardLabel: catalog.label,
            onGenerateRecap: _triggerDailyRun,
            onStopRecap: () => ref
                .read(aiTaskOrchestratorProvider.notifier)
                .cancel(dailyTaskId),
            onSkipTool: (tool) => ref
                .read(aiTaskOrchestratorProvider.notifier)
                .requestSkipTool(dailyTaskId, tool),
            onJumpThread: (tid, title, bid, floor, pid) => _peekDailyThread(
              tid,
              title: title,
              boardId: bid,
              floor: floor,
              postId: pid,
              sourceLabel: '昨日回顾',
            ),
            onResolveDreamProposal: (pid, accept) =>
                unawaited(_resolveDreamProposal(pid, accept)),
          )
        else
          DailyTodayView(
            key: ValueKey<String>(
              'daily_past_tab_${dateKey}_$_selectedBoardId',
            ),
            editions: editions,
            dismissedCardIds:
                _dailyArtifact?.payload.catchup?.dismissedCardIds ??
                const <String>{},
            preOpenSeenUpToMs: 0,
            localActiveCount: 0,
            lastEditionToMs: null,
            showCatchupBar: false,
            running: false,
            stageProgress: null,
            streamingEdition: null,
            legacyEntries: legacyEntries,
            focusedCardId: _focusedCardId,
            developerMode: devMode,
            currentMaxFloorByTid: _currentMaxFloorByTid,
            invalidatedCardIds: _invalidatedCardIds,
            regeneratingCardIds: _regeneratingCardIds,
            boardLabel: catalog.label,
            onTriggerCatchup: () {},
            onStopCatchup: () {},
            onDiscardPartialEdition: _discardPartialEdition,
            onJumpFloor: _jumpToCardFloor,
            onOpenThread: (tid, title, bid) => _peekDailyThread(
              tid,
              title: title,
              boardId: bid,
              sourceLabel: '历史追平',
            ),
            onOpenThreadFloor: (tid, title, bid, floor, pid) =>
                _peekDailyThread(
                  tid,
                  title: title,
                  boardId: bid,
                  floor: floor,
                  postId: pid,
                  sourceLabel: '历史追平',
                ),
            onToggleDismiss: _toggleCardDismissed,
            onRegenerateCard: null,
            onPreviewFloor: _previewFloorText,
            onInspectRunId: _openRunInspector,
          ),
      ],
    );
  }
}

class _PastDayEyebrowTabs extends StatelessWidget {
  const _PastDayEyebrowTabs({
    required this.selected,
    required this.editionCount,
    required this.onSelect,
  });

  final _PastDayTab selected;
  final int editionCount;
  final ValueChanged<_PastDayTab> onSelect;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    Widget tab(_PastDayTab value, String label, Key key) {
      final active = selected == value;
      return InkWell(
        key: key,
        onTap: () => onSelect(value),
        child: Container(
          padding: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: active ? tokens.accentPrimary : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: Text(
            label,
            style: type.uiLabel.copyWith(
              fontSize: 13.5,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active ? tokens.inkPrimary : tokens.inkMuted,
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Row(
        children: <Widget>[
          tab(_PastDayTab.recap, '回顾', const Key('past_tab_recap')),
          const SizedBox(width: 20),
          tab(
            _PastDayTab.catchup,
            '当天追平 ($editionCount)',
            const Key('past_tab_catchup'),
          ),
        ],
      ),
    );
  }
}
