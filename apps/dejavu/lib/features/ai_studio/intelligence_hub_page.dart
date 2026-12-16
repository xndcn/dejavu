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

import '../reader/image_reading_widgets.dart';
import '../../core/ai_task_orchestrator.dart';
import '../../core/forum_link_router.dart';
import '../../core/providers.dart';
import '../../core/settings_state.dart';
import '../debug/debug_ai_run_inspector.dart';
import '../reader/thread_peek_sheet.dart';
import '../settings/settings_subpages.dart' show AiEngineSettingsPage;
import '../search/contextual_find_bar.dart' show EditorialSearchAnchorButton;
import 'ai_studio_ui_bridge.dart';
import 'ai_task_companion_widgets.dart';
import 'daily_rail_panel.dart';
import 'daily_recap_view.dart';
import 'daily_today_view.dart';
import 'daily_reading.dart';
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

  static VoidCallback? _activeArchivePopoverDismiss;

  static bool get hasActiveArchivePopover =>
      _activeArchivePopoverDismiss != null;

  static bool dismissActiveArchivePopover() {
    final dismiss = _activeArchivePopoverDismiss;
    if (dismiss == null) return false;
    _activeArchivePopoverDismiss = null;
    dismiss();
    return true;
  }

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
  final Set<String> _discoveryDates = {};
  final Set<String> _datesWithFootprint = <String>{};
  final Map<String, int> _footprintCountByDate = <String, int>{};
  final Set<String> _datesWithRecap = <String>{};
  final Set<String> _datesWithEditions = <String>{};
  DayRecap? _yesterdayRecap;
  int _yesterdayFootprintCount = 0;
  int _yesterdayAfterActivityCount = 0;
  bool _yesterdaySlipDismissedToday = false;
  final Set<String> _justGeneratedYesterdayBoards = <String>{};
  int _footprintLoadEpoch = 0;
  final GlobalKey _archivePickerAnchorKey = GlobalKey();
  LivingArtifact? _dailyArtifact;
  bool _todayHasUnseen = false;
  final Map<String, bool> _boardHasUnseenToday = <String, bool>{};
  bool _showingLegacyCompat = false;
  int _preOpenSeenUpToMs = 0;
  int _localActiveCount = 0;
  int _localNewCount = 0;
  int _showFreshRequest = 0;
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

  final _readLayer = GlobalKey<DailyReadingLayerState>();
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
  String get _todayDateKey => _dates.first;
  String get _yesterdayDateKey => _dates[1];

  static const String _kDismissedYesterdaySlipPrefPrefix =
      'daily_yesterday_slip_dismissed_';

  String _yesterdaySlipPrefKey(String boardId) =>
      '$_kDismissedYesterdaySlipPrefPrefix${_siteId}_$_todayDateKey'
      '${boardId.isEmpty ? '' : '_$boardId'}';

  bool _readYesterdaySlipDismissed(String boardId) {
    final prefs = ref.read(appDependenciesProvider).prefs;
    return prefs.getBool(_yesterdaySlipPrefKey(boardId)) ?? false;
  }

  Future<void> _dismissYesterdaySlipForToday({bool markSilent = true}) async {
    final boardId = _selectedBoardId;
    final prefs = ref.read(appDependenciesProvider).prefs;
    final key = _yesterdaySlipPrefKey(boardId);
    if (markSilent) {
      unawaited(HapticFeedback.selectionClick());
    }
    if (mounted) {
      setState(() {
        _yesterdaySlipDismissedToday = true;
        _justGeneratedYesterdayBoards.remove(boardId);
      });
    }
    await prefs.setBool(key, true);
    // Prune stale dismissed keys from earlier days so SharedPreferences stays lean.
    final todayPrefix =
        '$_kDismissedYesterdaySlipPrefPrefix${_siteId}_$_todayDateKey';
    for (final existing in prefs.getKeys().toList(growable: false)) {
      if (existing.startsWith(_kDismissedYesterdaySlipPrefPrefix) &&
          !existing.startsWith(todayPrefix)) {
        unawaited(prefs.remove(existing));
      }
    }
  }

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
    final epoch = ++_footprintLoadEpoch;
    final repo = ref.read(forumRepositoryProvider);
    final store = ref.read(livingArtifactStoreProvider);
    final catalog = ref.read(boardCatalogProvider);
    final targetRoot = boardId.isEmpty ? '' : catalog.rootOf(boardId);
    final memory = (await store.load(
      repo.siteId,
      ReaderMemoryProfile.artifactId,
    ))?.payload.readerMemory;
    final discoveries = <String>{
      for (final hit in memory?.discoveries ?? const <SerendipityRead>[])
        if (!hit.resolved &&
            memory?.feedback(hit.threadId) == null &&
            (targetRoot.isEmpty || catalog.rootOf(hit.boardId) == targetRoot))
          hit.dateKey,
    };
    final footprintDates = <String>{};
    final footprintCountByDate = <String, int>{};
    final datesWithRecap = <String>{};
    final datesWithEditions = <String>{};
    DayRecap? yesterdayRecap;
    var yesterdayAfterActive = 0;

    for (final d in _dates.skip(1)) {
      final isYesterday = d == _yesterdayDateKey;
      final reads = await repo.loadDailyReads(d);
      final metadata = await repo.footprintMetadata(
        reads.map((r) => r.threadId),
      );
      var count = 0;
      for (final r in reads) {
        final meta = metadata[r.threadId];
        final bid = meta?.boardId ?? '';
        if (targetRoot.isNotEmpty &&
            (bid.isEmpty || catalog.rootOf(bid) != targetRoot)) {
          continue;
        }
        count++;
        if (isYesterday &&
            meta != null &&
            r.lastReplyCountSeen != null &&
            meta.replyCount > r.lastReplyCountSeen!) {
          yesterdayAfterActive++;
        }
      }
      if (count > 0) {
        footprintDates.add(d);
        footprintCountByDate[d] = count;
      }
      final loaded = await _loadDailyWithLegacyCompat(
        store,
        d,
        boardId,
        catalog,
      );
      final c = loaded.artifact?.payload.catchup;
      if (c?.recap != null) {
        datesWithRecap.add(d);
        if (isYesterday) {
          yesterdayRecap = c!.recap;
        }
      }
      if ((c?.editions.isNotEmpty ?? false) ||
          (loaded.artifact?.payload.timelineEntries.isNotEmpty ?? false)) {
        datesWithEditions.add(d);
      }
    }
    final dismissed = _readYesterdaySlipDismissed(boardId);
    if (!mounted || epoch != _footprintLoadEpoch) return;
    setState(() {
      _discoveryDates
        ..clear()
        ..addAll(discoveries);
      _datesWithFootprint
        ..clear()
        ..addAll(footprintDates);
      _footprintCountByDate
        ..clear()
        ..addAll(footprintCountByDate);
      _datesWithRecap
        ..clear()
        ..addAll(datesWithRecap);
      _datesWithEditions
        ..clear()
        ..addAll(datesWithEditions);
      _yesterdayRecap = yesterdayRecap;
      _yesterdayFootprintCount = footprintCountByDate[_yesterdayDateKey] ?? 0;
      _yesterdayAfterActivityCount = yesterdayAfterActive;
      _yesterdaySlipDismissedToday = dismissed;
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
    var localCount = (newCount: 0, repliedCount: 0);
    if (isToday) {
      final win = computeCatchupWindow(
        nowLocal: widget.clock().toLocal(),
        lastEditionToMs: catchup?.lastEditionToMs,
      );
      localCount = await repo.countLocalWindowActivityBreakdown(
        todayDateKey: win.dateKey,
        prevMaxTid: catchup?.maxObservedTid,
        previouslyCovered: catchup?.cardSeenThreadIds ?? const {},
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
      final interacted = await repo.interactedThreads(
        readRows.map((e) => e.threadId),
      );
      final boardIds = <String>{};
      final readTids = <String>{};
      var afterActive = 0;
      final metadata = await repo.footprintMetadata(
        readRows.map((r) => r.threadId),
      );
      for (final row in readRows) {
        final meta = metadata[row.threadId];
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
            origin: ReadOrigin.fromWire(row.origin),
            fullSeconds: row.fullSeconds,
            interacted: interacted.contains(row.threadId),
            activeSeconds: row.activeSeconds,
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

    DayRecap? loadedYesterdayRecap = _yesterdayRecap;
    if (isToday) {
      final yLoaded = await _loadDailyWithLegacyCompat(
        store,
        _yesterdayDateKey,
        activeBoardId,
        catalog,
      );
      loadedYesterdayRecap = yLoaded.artifact?.payload.catchup?.recap;
    } else if (dateKey == _yesterdayDateKey) {
      loadedYesterdayRecap = catchup?.recap;
    }
    final yDismissed = _readYesterdaySlipDismissed(activeBoardId);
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

    final hasFootprint =
        pastStats.footprints.isNotEmpty ||
        _discoveryDates.contains(dateKey) ||
        catchup?.recap != null;
    final hasEditions = (catchup?.editions.isNotEmpty ?? false);

    setState(() {
      _dailyArtifact = daily;
      _showingLegacyCompat = isLegacyCompat;
      _loadedDateKey = dateKey;
      _loadedBoardId = activeBoardId;
      _preOpenSeenUpToMs = preOpenSeen;
      _localActiveCount = localCount.newCount + localCount.repliedCount;
      _localNewCount = localCount.newCount;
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
      _yesterdayRecap = loadedYesterdayRecap;
      _yesterdaySlipDismissedToday = yDismissed;
      if (loadedYesterdayRecap != null) {
        _datesWithRecap.add(_yesterdayDateKey);
      } else {
        _datesWithRecap.remove(_yesterdayDateKey);
      }
      if (dateKey != _todayDateKey) {
        if (catchup?.recap != null) {
          _datesWithRecap.add(dateKey);
        }
        if (hasEditions ||
            (daily?.payload.timelineEntries.isNotEmpty ?? false)) {
          _datesWithEditions.add(dateKey);
        }
      }
      if (!isToday) {
        _pastDayTab = hasFootprint
            ? _PastDayTab.recap
            : (hasEditions ? _PastDayTab.catchup : _PastDayTab.recap);
      }
    });

    if (isToday) _scheduleSeenAfterPaint(dateKey, activeBoardId);
  }

  void _scheduleSeenAfterPaint(String dateKey, String activeBoardId) {
    final catchup = _dailyArtifact?.payload.catchup;
    final isLegacyCompat = _showingLegacyCompat;
    // Decision D2: advance `seenUpToMs` ONLY after this page actually displays
    // an unseen edition (`toMs > seenUpToMs`) of a native per-board artifact.
    final latestToMs = catchup?.lastEditionToMs;
    if (latestToMs != null && latestToMs > (catchup?.seenUpToMs ?? 0)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            _selectedDate != dateKey ||
            _selectedBoardId != activeBoardId) {
          return;
        }
        // Saved issues remain readable. Defer cursor writes until the run
        // ends because it saves a new edition from its starting snapshot.
        final tasks = ref.read(aiTaskOrchestratorProvider).tasks;
        final current =
            tasks[AiTaskOrchestrator.dailyKey(
              dateKey,
              boardId: activeBoardId,
            )] ??
            tasks[AiTaskOrchestrator.dailyKey(dateKey)];
        if (current?.isRunning == true) return;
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
    if (dateKey == _yesterdayDateKey) {
      _justGeneratedYesterdayBoards.remove(_selectedBoardId);
    }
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

  Future<void> _triggerDailyRun() =>
      _triggerDailyRunForDate(targetDate: _selectedDate, isToday: _isToday);

  Future<void> _triggerYesterdayRecapFromToday() async {
    unawaited(HapticFeedback.selectionClick());
    await _triggerDailyRunForDate(
      targetDate: _yesterdayDateKey,
      isToday: false,
    );
  }

  Future<void> _triggerDailyRunForDate({
    required String targetDate,
    required bool isToday,
  }) async {
    final targetBoardId = _selectedBoardId;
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
      daily: DailyPeekContext(
        card.threadId,
        card.title,
        card.boardId,
        follow: card.following,
      ),
    );
  }

  void _peekDailyThread(
    String threadId, {
    String? title,
    String? boardId,
    int? floor,
    String? postId,
    String sourceLabel = 'AI 日报',
    DailyPeekContext? daily,
  }) {
    unawaited(HapticFeedback.selectionClick());
    unawaited(
      _openDailyThreadPeek(
        threadId,
        title: title,
        boardId: boardId,
        floor: floor,
        postId: postId,
        daily: daily,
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
    DailyPeekContext? daily,
  }) async {
    final cleanPostId = postId?.trim().isNotEmpty == true
        ? postId!.trim()
        : null;
    if (!mounted) return;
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
      targetFloor: floor,
      daily: daily ?? DailyPeekContext(threadId, title ?? '', boardId ?? ''),
      onPeekUndo: (receipt, title) =>
          _readLayer.currentState?.offer(receipt, title),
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
            if (!mounted) return;
            _readLayer.currentState?.invalidate(selection.threadId);
            widget.onOpenThread(
              ThreadSelection(
                threadId: selection.threadId,
                locator: selection.locator,
                initialTitle: selection.initialTitle,
                boardId: selection.boardId,
                replyCount: selection.replyCount,
                filterAuthorId: selection.filterAuthorId,
                readOrigin: ReadOrigin.dailyBrief,
                returnToDaily: true,
                spotlightOnEnter: selection.spotlightOnEnter,
                spotlightIsAi: false,
              ),
            );
          },
        );
      },
      onEnterFullThread: (selection) {
        if (!mounted) return;
        final isOriginalThread = selection.threadId == threadId;
        _readLayer.currentState?.invalidate(selection.threadId);
        widget.onOpenThread(
          ThreadSelection(
            threadId: selection.threadId,
            locator: selection.locator,
            initialTitle:
                selection.initialTitle ?? (isOriginalThread ? title : null),
            boardId: selection.boardId ?? (isOriginalThread ? boardId : null),
            replyCount: selection.replyCount,
            filterAuthorId: selection.filterAuthorId,
            readOrigin: selection.readOrigin,
            readTopic: selection.readTopic,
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
        if (!mounted) return;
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

        await store.editMemory(
          _siteId,
          nowMs,
          (p) => p.resolveReadProposal(target!, accept, nowMs),
        );
        if (!mounted) return;
        ref.read(readerMemoryRevisionProvider.notifier).bump();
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
        if (_dailyArtifact?.id != base.id) return;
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

    final scopedYesterdayTaskId = AiTaskOrchestrator.dailyKey(
      _yesterdayDateKey,
      boardId: selectedBoardId.isEmpty ? null : selectedBoardId,
    );
    final legacyYesterdayTaskId = AiTaskOrchestrator.dailyKey(
      _yesterdayDateKey,
    );
    final scopedYesterdayTask = orchestratorState.tasks[scopedYesterdayTaskId];
    final yesterdayTaskId = scopedYesterdayTask != null
        ? scopedYesterdayTaskId
        : (orchestratorState.tasks[legacyYesterdayTaskId] != null
              ? legacyYesterdayTaskId
              : scopedYesterdayTaskId);
    final yesterdayTask = orchestratorState.tasks[yesterdayTaskId];
    final yesterdayRunning = yesterdayTask?.isRunning ?? false;

    // Use the just-saved snapshot while refreshing local stats and cursors.
    ref.listen<AiManagedTask?>(
      aiTaskOrchestratorProvider.select(
        (s) => s.tasks[scopedDailyTaskId] ?? s.tasks[legacyDailyTaskId],
      ),
      (prev, next) {
        if (!mounted || next == null) return;
        final finished = prev?.isRunning == true && !next.isRunning;
        if (finished && next.isCancelled) {
          // Cancellation leaves the saved issues in place. Flush any
          // deferred visit without reloading them.
          if (isToday &&
              _loadedDateKey == selectedDate &&
              _loadedBoardId == selectedBoardId) {
            _scheduleSeenAfterPaint(selectedDate, selectedBoardId);
          }
          return;
        }
        final artifactUpdated =
            next.resultArtifact != null &&
            !identical(prev?.resultArtifact, next.resultArtifact);
        if (artifactUpdated && next.id == scopedDailyTaskId) {
          setState(() => _dailyArtifact = next.resultArtifact);
        }
        if (finished || artifactUpdated) {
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
    // When staying on Today and triggering Yesterday's recap inline via Plan A slip,
    // refresh yesterday's recap summary automatically upon completion.
    ref.listen<AiManagedTask?>(
      aiTaskOrchestratorProvider.select(
        (s) => s.tasks[scopedYesterdayTaskId] ?? s.tasks[legacyYesterdayTaskId],
      ),
      (prev, next) {
        if (!mounted || next == null || selectedDate == _yesterdayDateKey) {
          return;
        }
        final finishedNormally =
            prev?.isRunning == true && !next.isRunning && !next.isCancelled;
        final artifactUpdated =
            next.resultArtifact != null &&
            !identical(prev?.resultArtifact, next.resultArtifact);
        if (finishedNormally || artifactUpdated) {
          if (finishedNormally && !next.isFailed) {
            _justGeneratedYesterdayBoards.add(selectedBoardId);
          }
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
    final livePage =
        running &&
        (isToday || _pastDayTab == _PastDayTab.recap || editions.isEmpty);
    final showBoardTabs = visibleRoots.length >= 2;
    final effectiveLastEditionToMs = catchup?.lastEditionToMs;
    return DailyReadingLayer(
      key: _readLayer,
      payload: catchup,
      footprints: _pastDayLocalStats.footprints,
      open: (t, floor, pid) => _peekDailyThread(
        t.tid,
        title: t.title,
        boardId: t.board,
        floor: floor,
        postId: pid,
        daily: t,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final profile = DejavuLayoutProfile.of(context);
          final width = constraints.maxWidth;
          final isPhoneLandscape = profile.isPhoneLandscape;
          final isExpanded = width >= 1200 && !isPhoneLandscape;
          final isCompact = !profile.usesMasterDetail;
          final hairlinePhase = running
              ? mapAiRunPhase(dailyTask?.ledger?.phase ?? AiRunPhase.tooling)
              : (isToday && yesterdayRunning)
              ? mapAiRunPhase(
                  yesterdayTask?.ledger?.phase ?? AiRunPhase.tooling,
                )
              : switch (dailyTask?.status) {
                  AiTaskStatus.completed => EditorialAiProgressPhase.completed,
                  AiTaskStatus.failed => EditorialAiProgressPhase.failed,
                  AiTaskStatus.cancelled => EditorialAiProgressPhase.cancelled,
                  _ => EditorialAiProgressPhase.idle,
                };

          return ColoredBox(
            color: tokens.bgCanvas,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (isPhoneLandscape)
                  _buildPhoneLandscapeMasthead(
                    tokens,
                    type,
                    roots: visibleRoots,
                    showBoardTabs: showBoardTabs,
                    selectedBoardId: selectedBoardId,
                    selectedDate: selectedDate,
                    orchestratorState: orchestratorState,
                    hairlinePhase: hairlinePhase,
                    running: running,
                    isToday: isToday,
                    yesterdayRunning: yesterdayRunning,
                    dailyTaskId: dailyTaskId,
                  )
                else ...<Widget>[
                  _buildMasthead(
                    tokens,
                    type,
                    isCompact: isCompact,
                    isExpanded: isExpanded,
                    hairlinePhase: hairlinePhase,
                    aiSearchRunning: aiSearchTask?.isRunning ?? false,
                    aiSearchUnread: aiSearchTask?.unreadCompleted ?? false,
                    latestEdition: livePage ? null : latestEdition,
                    recap: livePage ? null : dayRecap,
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
                ],
                if (isPhoneLandscape)
                  () {
                    final landscapeStrip = running
                        ? SafeArea(
                            top: false,
                            left: false,
                            right: true,
                            bottom: false,
                            child: _buildStickyCompactCatchupBar(
                              tokens,
                              type,
                              running: running,
                              dailyTask: dailyTask,
                              lastEditionToMs: effectiveLastEditionToMs,
                              dailyTaskId: dailyTaskId,
                            ),
                          )
                        : const SizedBox.shrink();
                    if (MediaQuery.disableAnimationsOf(context)) {
                      return landscapeStrip;
                    }
                    return AnimatedSize(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: landscapeStrip,
                    );
                  }()
                else if (isCompact)
                  () {
                    final compactChrome =
                        (_compactChromeCollapsed &&
                            !running &&
                            !(isToday && yesterdayRunning))
                        ? const SizedBox.shrink()
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              _buildDateRuler(
                                tokens,
                                type,
                                selectedDate: selectedDate,
                                yesterdayRunning: yesterdayRunning,
                                isCompact: isCompact,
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
                          );
                    if (MediaQuery.disableAnimationsOf(context)) {
                      return compactChrome;
                    }
                    return AnimatedSize(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: compactChrome,
                    );
                  }()
                else
                  _buildDateRuler(
                    tokens,
                    type,
                    selectedDate: selectedDate,
                    yesterdayRunning: yesterdayRunning,
                    isCompact: isCompact,
                  ),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Expanded(
                        child: NotificationListener<ScrollNotification>(
                          onNotification: isCompact
                              ? _handleBodyScrollNotification
                              : null,
                          child: SafeArea(
                            top: false,
                            left: false,
                            right: !profile.isDesktopPlatform,
                            bottom: isPhoneLandscape,
                            child: SingleChildScrollView(
                              controller: _bodyScrollController,
                              padding: EdgeInsets.fromLTRB(
                                isCompact ? 12 : 20,
                                isPhoneLandscape ? 10 : 14,
                                isCompact ? 12 : 20,
                                isCompact ? 88 : (isPhoneLandscape ? 18 : 32),
                              ),
                              child: Center(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 680,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: <Widget>[
                                      _buildErrorBanners(
                                        tokens,
                                        type,
                                        dailyTask,
                                        yesterdayTask: isToday
                                            ? yesterdayTask
                                            : null,
                                      ),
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
                                          localNewCount: _localNewCount,
                                          nowMs: widget
                                              .clock()
                                              .millisecondsSinceEpoch,
                                          showFreshRequest: _showFreshRequest,
                                          lastEditionToMs:
                                              effectiveLastEditionToMs,
                                          showCatchupBar: true,
                                          stickyCatchupBarExternallyRendered:
                                              isCompact || isPhoneLandscape,
                                          topInsertBanner: _buildYesterdaySlip(
                                            tokens,
                                            type,
                                            yesterdayRunning: yesterdayRunning,
                                            yesterdayTask: yesterdayTask,
                                            yesterdayTaskId: yesterdayTaskId,
                                          ),
                                          running: running,
                                          stageProgress:
                                              dailyTask?.stageProgress,
                                          stepLedger: dailyTask?.ledger,
                                          elapsedMs: dailyTask == null
                                              ? 0
                                              : dailyTask.liveElapsedMs(
                                                  DateTime.now()
                                                      .toUtc()
                                                      .millisecondsSinceEpoch,
                                                ),
                                          streamingEdition: dailyTask
                                              ?.streamingCatchupEdition,
                                          legacyEntries:
                                              _dailyArtifact
                                                  ?.payload
                                                  .timelineEntries ??
                                              const <TimelineDeltaEntry>[],
                                          focusedCardId: _focusedCardId,
                                          developerMode: devMode,
                                          currentMaxFloorByTid:
                                              _currentMaxFloorByTid,
                                          invalidatedCardIds:
                                              _invalidatedCardIds,
                                          regeneratingCardIds:
                                              _regeneratingCardIds,
                                          boardLabel: catalog.label,
                                          onTriggerCatchup: _triggerDailyRun,
                                          onStopCatchup: () => ref
                                              .read(
                                                aiTaskOrchestratorProvider
                                                    .notifier,
                                              )
                                              .cancel(dailyTaskId),
                                          onSkipTool: (tool) => ref
                                              .read(
                                                aiTaskOrchestratorProvider
                                                    .notifier,
                                              )
                                              .requestSkipTool(
                                                dailyTaskId,
                                                tool,
                                              ),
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
                      ),
                      if (isExpanded)
                        SafeArea(
                          top: false,
                          left: false,
                          right: !profile.isDesktopPlatform,
                          bottom: !profile.isDesktopPlatform,
                          child: DailyRailPanel(
                            onShowFresh: () =>
                                setState(() => _showFreshRequest++),
                            onOpenFresh: (r) => _peekDailyThread(
                              r.threadId,
                              daily: latestEdition == null
                                  ? null
                                  : DailyPeekContext.issue(
                                      latestEdition,
                                      r.threadId,
                                      r.title,
                                      r.boardId,
                                      catalog: true,
                                    ),
                              title: r.title,
                              boardId: r.boardId,
                              floor: 1,
                            ),
                            streaming: livePage,
                            latestEdition: livePage
                                ? dailyTask?.streamingCatchupEdition
                                : latestEdition,
                            recap: livePage
                                ? dailyTask?.streamingRecap
                                : dayRecap,
                            preferRecap:
                                !isToday && _pastDayTab == _PastDayTab.recap,
                            boardLabel: catalog.label,
                            developerMode: devMode,
                            onInspectRunId: _openRunInspector,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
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
    final compactMaxTimelineH = math
        .min(220.0, MediaQuery.sizeOf(context).height * 0.32)
        .clamp(120.0, 220.0);

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: running
          ? EditorialLiveStepLedger(
              thumbnailBuilder: ReadingThumbnail.new,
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
              maxTimelineHeight: compactMaxTimelineH,
              onSkipTool: (tool) => ref
                  .read(aiTaskOrchestratorProvider.notifier)
                  .requestSkipTool(dailyTaskId, tool),
              onStop: () => ref
                  .read(aiTaskOrchestratorProvider.notifier)
                  .cancel(dailyTaskId),
            )
          : LayoutBuilder(
              key: const Key('daily_catchup_bar'),
              builder: (context, box) {
                final subtitle = DailyActivityText(
                  lastEditionToMs: lastEditionToMs,
                  nowMs: widget.clock().millisecondsSinceEpoch,
                  newCount: _localNewCount,
                  repliedCount: _localActiveCount - _localNewCount,
                );
                final button = EditorialButton(
                  key: const Key('daily_catchup_trigger_btn'),
                  label: '追平',
                  icon: FLucideIcons.sparkles,
                  variant: EditorialButtonVariant.ai,
                  compact: true,
                  onPressed: _triggerDailyRun,
                );
                if (_localNewCount > 0 &&
                    _localActiveCount > _localNewCount &&
                    box.maxWidth <
                        90 +
                            MediaQuery.textScalerOf(context).scale(12.5) * 16) {
                  return Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    runSpacing: 4,
                    children: [subtitle, button],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: subtitle),
                    const SizedBox(width: 8),
                    button,
                  ],
                );
              },
            ),
    );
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
    final title = Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '✦ ',
            style: TextStyle(color: tokens.accentAi),
          ),
          const TextSpan(text: 'AI 日报'),
        ],
      ),
      key: const Key('hub_masthead_title'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: type.threadHeroTitle.copyWith(fontSize: isCompact ? 17 : 19),
    );
    return SafeArea(
      bottom: false,
      child: Stack(
        children: <Widget>[
          Container(
            width: double.infinity,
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
                      Expanded(child: title),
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
                      title,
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

  /// Single-row 42px fused editorial masthead for phone landscape:
  /// Left: `✦ 日报` + board eyebrow strip + `今日追平 | 昨日回顾`
  /// Right: `往期 ▾` + `✦ 追平` + `🔍`
  Widget _buildPhoneLandscapeMasthead(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required List<Board> roots,
    required bool showBoardTabs,
    required String selectedBoardId,
    required String selectedDate,
    required AiOrchestratorState orchestratorState,
    required EditorialAiProgressPhase hairlinePhase,
    required bool running,
    required bool isToday,
    required bool yesterdayRunning,
    required String dailyTaskId,
  }) {
    final todayKey = _todayDateKey;
    final yesterdayKey = _yesterdayDateKey;
    final todayActive = selectedDate == todayKey;
    final yesterdayActive = selectedDate == yesterdayKey;
    final archiveSelected = !todayActive && !yesterdayActive;
    final yesterdayHasFp = _datesWithFootprint.contains(yesterdayKey);
    final yesterdaySealed = _datesWithRecap.contains(yesterdayKey);

    Widget inlineTab({
      required Key key,
      required String label,
      required bool active,
      required Color activeColor,
      required VoidCallback onTap,
      Widget? dot,
    }) {
      return InkWell(
        key: key,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 42),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: active ? activeColor : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (dot != null) ...<Widget>[dot, const SizedBox(width: 4)],
              Text(
                label,
                style: type.uiLabel.copyWith(
                  fontSize: 12,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: active ? tokens.inkPrimary : tokens.inkMuted,
                ),
              ),
            ],
          ),
        ),
      );
    }

    Widget? yesterdayDot;
    if (yesterdayRunning) {
      yesterdayDot = const AiStatusBreathingDot(
        key: Key('yesterday_tab_running_dot'),
        running: true,
        size: 5,
      );
    } else if (yesterdaySealed) {
      yesterdayDot = Container(
        key: Key('recap_sealed_dot_$yesterdayKey'),
        width: 5,
        height: 5,
        decoration: BoxDecoration(
          color: tokens.accentAi,
          shape: BoxShape.circle,
        ),
      );
    } else if (yesterdayHasFp) {
      yesterdayDot = Container(
        key: Key('footprint_dot_$yesterdayKey'),
        width: 5,
        height: 5,
        decoration: BoxDecoration(
          color: tokens.accentPrimary,
          shape: BoxShape.circle,
        ),
      );
    }

    return ColoredBox(
      color: tokens.bgSurface,
      child: SafeArea(
        top: true,
        left: false,
        right: true,
        bottom: false,
        child: Stack(
          key: const Key('hub_landscape_fused_masthead'),
          children: <Widget>[
            Container(
              constraints: const BoxConstraints(minHeight: 42),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: tokens.bgSurface,
                border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: <Widget>[
                          Icon(
                            FLucideIcons.sparkles,
                            size: 13,
                            color: tokens.accentAi,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            '✦ 日报',
                            key: const Key('hub_masthead_title'),
                            style: type.uiLabel.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: tokens.inkPrimary,
                            ),
                          ),
                          if (showBoardTabs) ...<Widget>[
                            const SizedBox(width: 8),
                            Container(
                              width: 1,
                              height: 14,
                              color: tokens.borderSubtle,
                            ),
                            const SizedBox(width: 6),
                            for (final board in roots)
                              inlineTab(
                                key: ValueKey<String>(
                                  'hub_board_tab_${board.id}',
                                ),
                                label: board.name,
                                active: board.id == selectedBoardId,
                                activeColor: tokens.accentAi,
                                onTap: () => _selectBoard(board.id),
                                dot:
                                    orchestratorState
                                            .tasks[AiTaskOrchestrator.dailyKey(
                                              selectedDate,
                                              boardId: board.id,
                                            )]
                                            ?.isRunning ==
                                        true
                                    ? const AiStatusBreathingDot(
                                        running: true,
                                        size: 5,
                                      )
                                    : null,
                              ),
                          ],
                          const SizedBox(width: 6),
                          Container(
                            width: 1,
                            height: 14,
                            color: tokens.borderSubtle,
                          ),
                          const SizedBox(width: 4),
                          inlineTab(
                            key: Key('date_ruler_$todayKey'),
                            label: '今日追平',
                            active: todayActive,
                            activeColor: tokens.accentAi,
                            onTap: () => unawaited(_selectDate(todayKey)),
                            dot: _todayHasUnseen
                                ? Container(
                                    key: const Key('today_unseen_dot'),
                                    width: 5,
                                    height: 5,
                                    decoration: BoxDecoration(
                                      color: tokens.semanticPositive,
                                      shape: BoxShape.circle,
                                    ),
                                  )
                                : null,
                          ),
                          inlineTab(
                            key: Key('date_ruler_$yesterdayKey'),
                            label: '昨日回顾',
                            active: yesterdayActive,
                            activeColor: tokens.accentPrimary,
                            onTap: () => unawaited(_selectDate(yesterdayKey)),
                            dot: yesterdayDot,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  InkWell(
                    key: const Key('daily_archive_picker_btn'),
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                    onTap: () => unawaited(
                      _openArchiveDatePicker(
                        selectedDate: selectedDate,
                        isCompact: true,
                      ),
                    ),
                    child: Container(
                      key: _archivePickerAnchorKey,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: archiveSelected
                            ? tokens.accentAiSoft
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rSm,
                        ),
                        border: Border.all(
                          color: archiveSelected
                              ? tokens.accentAiBorder
                              : tokens.borderSubtle,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            archiveSelected
                                ? _shortDateLabel(selectedDate)
                                : '往期',
                            style: type.metaMono.copyWith(
                              fontSize: 11,
                              color: archiveSelected
                                  ? tokens.accentAi
                                  : tokens.inkSecondary,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            FLucideIcons.chevronDown,
                            size: 11,
                            color: archiveSelected
                                ? tokens.accentAi
                                : tokens.inkMuted,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (isToday) ...<Widget>[
                    const SizedBox(width: 6),
                    EditorialButton(
                      key: const Key('daily_catchup_trigger_btn'),
                      label: running ? '停止' : '追平',
                      icon: running
                          ? FLucideIcons.square
                          : FLucideIcons.sparkles,
                      variant: running
                          ? EditorialButtonVariant.subtle
                          : EditorialButtonVariant.ai,
                      compact: true,
                      onPressed: running
                          ? () => ref
                                .read(aiTaskOrchestratorProvider.notifier)
                                .cancel(dailyTaskId)
                          : _triggerDailyRun,
                    ),
                  ],
                  const SizedBox(width: 4),
                  EditorialSearchAnchorButton(
                    buttonKey: const Key('hub_landscape_search_btn'),
                    tooltip: 'AI 搜索',
                    onPressed: () => ref
                        .read(globalSearchLauncherProvider)
                        .openSearch
                        ?.call(startInAi: true),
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
    final isDesktop = DejavuLayoutProfile.of(context).isDesktopPlatform;
    return Container(
      key: const Key('hub_board_eyebrow_tabs'),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: SafeArea(
        top: false,
        left: false,
        right: !isDesktop,
        bottom: false,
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
                            color: active
                                ? tokens.accentAi
                                : Colors.transparent,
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
                              color: active
                                  ? tokens.inkPrimary
                                  : tokens.inkMuted,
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
      ),
    );
  }

  static String _shortDateLabel(String dateKey) => dateKey.length >= 10
      ? dateKey.substring(5).replaceFirst('-', '/')
      : dateKey;

  static String _weekdayCn(String dateKey) {
    final dt = DateTime.tryParse(dateKey);
    if (dt == null) return '';
    const names = <String>['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    return names[dt.weekday - 1];
  }

  Widget _buildDateRuler(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required String selectedDate,
    required bool yesterdayRunning,
    required bool isCompact,
  }) {
    final todayKey = _todayDateKey;
    final yesterdayKey = _yesterdayDateKey;
    final todayActive = selectedDate == todayKey;
    final yesterdayActive = selectedDate == yesterdayKey;
    final archiveSelected = !todayActive && !yesterdayActive;
    final yesterdayHasFp = _datesWithFootprint.contains(yesterdayKey);
    final yesterdaySealed = _datesWithRecap.contains(yesterdayKey);
    final archiveCountWithData = _dates
        .skip(2)
        .where(
          (d) =>
              _datesWithFootprint.contains(d) ||
              _discoveryDates.contains(d) ||
              _datesWithRecap.contains(d) ||
              _datesWithEditions.contains(d),
        )
        .length;

    Widget navTab({
      required Key key,
      required String label,
      required bool active,
      required Color activeColor,
      required VoidCallback onTap,
      Widget? leadingDot,
      String? trailingCount,
    }) {
      return Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: key,
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.only(top: 9, bottom: 7),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: active ? activeColor : Colors.transparent,
                  width: 2,
                ),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (leadingDot != null) ...<Widget>[
                  leadingDot,
                  const SizedBox(width: 5),
                ],
                Text(
                  label,
                  style: type.uiLabel.copyWith(
                    fontSize: 13,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    color: active ? tokens.inkPrimary : tokens.inkMuted,
                  ),
                ),
                if (trailingCount != null) ...<Widget>[
                  const SizedBox(width: 4),
                  Text(
                    trailingCount,
                    style: type.metaMono.copyWith(
                      fontSize: 10.5,
                      color: active ? tokens.inkSecondary : tokens.inkMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    Widget? yesterdayDot;
    if (yesterdayRunning) {
      yesterdayDot = const AiStatusBreathingDot(
        key: Key('yesterday_tab_running_dot'),
        running: true,
        size: 5.5,
      );
    } else if (yesterdaySealed) {
      yesterdayDot = Container(
        key: Key('recap_sealed_dot_$yesterdayKey'),
        width: 5.5,
        height: 5.5,
        decoration: BoxDecoration(
          color: tokens.accentAi,
          shape: BoxShape.circle,
        ),
      );
    } else if (yesterdayHasFp) {
      yesterdayDot = Container(
        key: Key('footprint_dot_$yesterdayKey'),
        width: 5.5,
        height: 5.5,
        decoration: BoxDecoration(
          color: tokens.accentPrimary,
          shape: BoxShape.circle,
        ),
      );
    }

    // Keep both tab names and their state dots fully visible before
    // adding secondary counts or a duplicate running label.
    final tight =
        isCompact &&
        MediaQuery.sizeOf(context).width <
            MediaQuery.textScalerOf(context).scale(13) * 21;
    final String? yesterdayMeta;
    if (yesterdayRunning) {
      yesterdayMeta = '生成中';
    } else if (!yesterdaySealed && _yesterdayFootprintCount > 0) {
      yesterdayMeta = '· $_yesterdayFootprintCount帖';
    } else {
      yesterdayMeta = null;
    }

    final isDesktop = DejavuLayoutProfile.of(context).isDesktopPlatform;
    return Container(
      key: const Key('daily_date_nav_strip'),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: SafeArea(
        top: false,
        left: false,
        right: !isDesktop,
        bottom: false,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: isCompact ? 12 : 16),
          child: Row(
            children: <Widget>[
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: <Widget>[
                      navTab(
                        key: Key('date_ruler_$todayKey'),
                        label: '今日追平',
                        active: todayActive,
                        activeColor: tokens.accentAi,
                        onTap: () => unawaited(_selectDate(todayKey)),
                        leadingDot: _todayHasUnseen
                            ? Container(
                                key: const Key('today_unseen_dot'),
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: tokens.semanticPositive,
                                  shape: BoxShape.circle,
                                ),
                              )
                            : null,
                      ),
                      const SizedBox(width: 18),
                      navTab(
                        key: Key('date_ruler_$yesterdayKey'),
                        label: '昨日回顾',
                        active: yesterdayActive,
                        activeColor: tokens.accentPrimary,
                        onTap: () => unawaited(_selectDate(yesterdayKey)),
                        leadingDot: yesterdayDot,
                        trailingCount: tight ? null : yesterdayMeta,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Material(
                type: MaterialType.transparency,
                child: InkWell(
                  key: const Key('daily_archive_picker_btn'),
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  onTap: () => unawaited(
                    _openArchiveDatePicker(
                      selectedDate: selectedDate,
                      isCompact: isCompact,
                    ),
                  ),
                  child: Container(
                    key: _archivePickerAnchorKey,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: archiveSelected
                          ? tokens.accentAiSoft
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rSm,
                      ),
                      border: Border.all(
                        color: archiveSelected
                            ? tokens.accentAiBorder
                            : tokens.borderSubtle,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          FLucideIcons.calendar,
                          size: 12.5,
                          color: archiveSelected
                              ? tokens.accentAi
                              : tokens.inkMuted,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          archiveSelected
                              ? _shortDateLabel(selectedDate)
                              : '往期',
                          style: type.metaMono.copyWith(
                            fontSize: 11.5,
                            fontWeight: archiveSelected
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: archiveSelected
                                ? tokens.accentAi
                                : tokens.inkSecondary,
                          ),
                        ),
                        if (!archiveSelected &&
                            archiveCountWithData > 0) ...<Widget>[
                          const SizedBox(width: 4),
                          Container(
                            width: 4.5,
                            height: 4.5,
                            decoration: BoxDecoration(
                              color: tokens.accentPrimary,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ],
                        const SizedBox(width: 3),
                        Icon(
                          FLucideIcons.chevronDown,
                          size: 12,
                          color: archiveSelected
                              ? tokens.accentAi
                              : tokens.inkMuted,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openArchiveDatePicker({
    required String selectedDate,
    required bool isCompact,
  }) async {
    unawaited(HapticFeedback.selectionClick());
    final archiveDates = _dates.skip(2).toList(growable: false);
    final anchorRect = editorialAnchorRectFromContext(
      _archivePickerAnchorKey.currentContext,
    );
    if (!isCompact && anchorRect != null) {
      IntelligenceHubPage.dismissActiveArchivePopover();
      await showEditorialAnchoredPopover<void>(
        context: context,
        anchorRect: anchorRect,
        width: 268,
        margin: 12,
        gap: 6,
        align: EditorialPopoverHorizontalAlign.right,
        barrierLabel: '关闭往期档案选择',
        surfaceKey: const Key('daily_archive_popover'),
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
        builder: (popCtx, close) {
          IntelligenceHubPage._activeArchivePopoverDismiss = close;
          return _buildArchiveDateListBody(
            popCtx,
            archiveDates: archiveDates,
            selectedDate: selectedDate,
            onPick: (dateKey) {
              close();
              unawaited(_selectDate(dateKey));
            },
            showHeader: true,
          );
        },
      ).whenComplete(() {
        IntelligenceHubPage._activeArchivePopoverDismiss = null;
      });
      return;
    }
    await showEditorialAdaptiveSheet<void>(
      context: context,
      builder: (sheetCtx, isDialog) {
        final maxH = math.min(440.0, MediaQuery.sizeOf(sheetCtx).height * 0.65);
        return EditorialSheetContainer(
          isDialog: isDialog,
          title: '往期日报与足迹',
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxH),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
              child: _buildArchiveDateListBody(
                sheetCtx,
                archiveDates: archiveDates,
                selectedDate: selectedDate,
                onPick: (dateKey) {
                  Navigator.of(sheetCtx).pop();
                  unawaited(_selectDate(dateKey));
                },
                showHeader: false,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildArchiveDateListBody(
    BuildContext context, {
    required List<String> archiveDates,
    required String selectedDate,
    required ValueChanged<String> onPick,
    required bool showHeader,
  }) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (showHeader) ...<Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
            child: Text(
              '近 14 日往期档案',
              style: type.metaMono.copyWith(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: tokens.inkMuted,
              ),
            ),
          ),
          Divider(height: 1, color: tokens.borderSubtle),
          const SizedBox(height: 4),
        ],
        ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: archiveDates.length,
          separatorBuilder: (_, _) => const SizedBox(height: 2),
          itemBuilder: (ctx, index) {
            final d = archiveDates[index];
            final active = d == selectedDate;
            final fpCount = _footprintCountByDate[d] ?? 0;
            final hasRecap = _datesWithRecap.contains(d);
            final hasEditions = _datesWithEditions.contains(d);
            final String statusText;
            final Color statusColor;
            if (hasRecap) {
              statusText = fpCount > 0 ? '已封卷 · $fpCount帖' : '已封卷';
              statusColor = tokens.accentAi;
            } else if (fpCount > 0) {
              statusText = '$fpCount 帖足迹';
              statusColor = tokens.accentPrimary;
            } else if (hasEditions) {
              statusText = '有追平';
              statusColor = tokens.inkSecondary;
            } else {
              statusText = '无记录';
              statusColor = tokens.inkMuted;
            }
            return Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: Key('date_ruler_$d'),
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                onTap: () => onPick(d),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: active ? tokens.accentAiSoft : Colors.transparent,
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  ),
                  child: Row(
                    children: <Widget>[
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: hasRecap
                              ? tokens.accentAi
                              : (fpCount > 0
                                    ? tokens.accentPrimary
                                    : (hasEditions
                                          ? tokens.borderStrong
                                          : Colors.transparent)),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${_shortDateLabel(d)} · ${_weekdayCn(d)}',
                          style: type.metaMono.copyWith(
                            fontSize: 12,
                            fontWeight: active
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: active ? tokens.accentAi : tokens.inkPrimary,
                          ),
                        ),
                      ),
                      Text(
                        statusText,
                        style: type.metaMono.copyWith(
                          fontSize: 11,
                          color: statusColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget? _buildYesterdaySlip(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required bool yesterdayRunning,
    required AiManagedTask? yesterdayTask,
    required String yesterdayTaskId,
  }) {
    if (_yesterdayFootprintCount <= 0 && !yesterdayRunning) {
      return null;
    }

    if (yesterdayRunning) {
      final p = yesterdayTask?.stageProgress;
      final snap = yesterdayTask?.ledger;
      final steps = snap != null && snap.steps.isNotEmpty
          ? mapAiStepEntries(snap.steps)
          : <EditorialLiveStep>[
              EditorialLiveStep(
                id: 'stage_${p?.stepIndex ?? 1}',
                title: p?.title ?? '整理昨日足迹',
                detail:
                    p?.detail ??
                    '正在封卷 ${_shortDateLabel(_yesterdayDateKey)} 昨日手账…',
                status: EditorialStepStatus.running,
              ),
            ];
      final headline = snap?.headline?.trim().isNotEmpty == true
          ? snap!.headline!
          : (p?.title ?? '正在封卷昨日手账');
      final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      return EditorialLiveStepLedger(
        thumbnailBuilder: ReadingThumbnail.new,
        key: const Key('daily_yesterday_slip_progress'),
        phase: snap != null
            ? mapAiRunPhase(snap.phase)
            : EditorialAiProgressPhase.tooling,
        headline: '昨日手账 · $headline',
        steps: steps,
        elapsedMs: yesterdayTask?.liveElapsedMs(nowMs) ?? 0,
        effortLabel: snap?.effortLabel,
        maxTimelineHeight: 260,
        onSkipTool: (tool) => ref
            .read(aiTaskOrchestratorProvider.notifier)
            .requestSkipTool(yesterdayTaskId, tool),
        onStop: () => ref
            .read(aiTaskOrchestratorProvider.notifier)
            .cancel(yesterdayTaskId),
      );
    }

    if (_yesterdaySlipDismissedToday) {
      return null;
    }

    final sealed = _yesterdayRecap;
    if (sealed != null) {
      // Only show the sealed preview bookmark when the recap was generated
      // for this board during this session (so users who already read
      // yesterday's recap don't see a sticky banner all day).
      if (!_justGeneratedYesterdayBoards.contains(_selectedBoardId)) {
        return null;
      }
      final previewTitle = sealed.hasJournal && sealed.journalTitle.isNotEmpty
          ? '《${sealed.journalTitle}》'
          : (sealed.dayLine.isNotEmpty ? sealed.dayLine : '昨日手账已就绪');
      final closureSuffix = sealed.readUpdates.isNotEmpty
          ? ' · ${sealed.readUpdates.length} 帖有新结局'
          : '';
      return Container(
        key: const Key('daily_yesterday_slip_sealed'),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
        decoration: BoxDecoration(
          color: tokens.bgSurface,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
          border: Border.all(color: tokens.borderSubtle),
        ),
        child: Container(
          padding: const EdgeInsets.only(left: 11),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: tokens.accentAi, width: 2.5),
            ),
          ),
          child: Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      '✦ 昨日手账已封卷 · ${_shortDateLabel(_yesterdayDateKey)}',
                      style: type.metaMono.copyWith(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.accentAi,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$previewTitle$closureSuffix',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: type.uiLabel.copyWith(
                        fontSize: 13,
                        height: 1.4,
                        color: tokens.inkPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  EditorialButton(
                    key: const Key('daily_yesterday_slip_open_btn'),
                    label: '展读',
                    icon: FLucideIcons.arrowRight,
                    variant: EditorialButtonVariant.ai,
                    compact: true,
                    onPressed: () {
                      _justGeneratedYesterdayBoards.remove(_selectedBoardId);
                      unawaited(_selectDate(_yesterdayDateKey));
                    },
                  ),
                  const SizedBox(width: 2),
                  Tooltip(
                    message: '今日不再提示',
                    child: IconButton(
                      key: const Key('daily_yesterday_slip_dismiss_btn'),
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 36,
                        minHeight: 36,
                      ),
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        FLucideIcons.x,
                        size: 14,
                        color: tokens.inkMuted,
                      ),
                      onPressed: () =>
                          unawaited(_dismissYesterdaySlipForToday()),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final action = Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Material(
          color: tokens.accentAiSoft,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            side: BorderSide(color: tokens.accentAiBorder),
          ),
          child: InkWell(
            key: const Key('daily_yesterday_slip_generate_btn'),
            onTap: () => unawaited(_triggerYesterdayRecapFromToday()),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(FLucideIcons.sparkles, size: 13, color: tokens.accentAi),
                  const SizedBox(width: 5),
                  Text(
                    '生成回顾',
                    style: type.uiLabel.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.accentAi,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 2),
        Tooltip(
          message: '今日不再提示',
          child: IconButton(
            key: const Key('daily_yesterday_slip_dismiss_btn'),
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            padding: EdgeInsets.zero,
            icon: Icon(FLucideIcons.x, size: 14, color: tokens.inkMuted),
            onPressed: () => unawaited(_dismissYesterdaySlipForToday()),
          ),
        ),
      ],
    );
    return LayoutBuilder(
      key: const Key('daily_yesterday_slip'),
      builder: (context, box) {
        final compact = box.maxWidth < 500;
        final summary = compact
            ? '已读 $_yesterdayFootprintCount 帖${_yesterdayAfterActivityCount > 0 ? ' · $_yesterdayAfterActivityCount 帖有新回复' : ''}'
            : _yesterdayAfterActivityCount > 0
            ? '昨天读了 $_yesterdayFootprintCount 帖，其中 $_yesterdayAfterActivityCount 帖在你走后有新回复'
            : '昨天读了 $_yesterdayFootprintCount 帖，尚未整理昨日手账';
        final copy = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '昨日手账待封卷 · ${_shortDateLabel(_yesterdayDateKey)}',
              style: type.metaMono.copyWith(
                fontWeight: FontWeight.w600,
                color: tokens.accentPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              summary,
              style: type.uiLabel.copyWith(
                fontSize: 12.5,
                color: tokens.inkSecondary,
              ),
            ),
          ],
        );
        final stack =
            box.maxWidth <
            MediaQuery.textScalerOf(context).scale(12.5) * 23 + 44;
        return Container(
          padding: const EdgeInsets.only(left: 12, right: 4, top: 8, bottom: 8),
          decoration: BoxDecoration(
            color: tokens.bgSurface,
            border: Border(
              left: BorderSide(color: tokens.accentPrimary, width: 2.5),
            ),
          ),
          child: stack
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [copy, const SizedBox(height: 8), action],
                )
              : Row(
                  children: [
                    Expanded(child: copy),
                    const SizedBox(width: 8),
                    action,
                  ],
                ),
        );
      },
    );
  }

  Widget _buildErrorBanners(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    AiManagedTask? task, {
    AiManagedTask? yesterdayTask,
  }) {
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
    void appendTaskFailure(
      AiManagedTask? failedTask, {
      required VoidCallback onRetry,
      String prefix = '',
    }) {
      if (failedTask == null || !failedTask.isFailed) return;
      if (failedTask.outputLimitError != null) {
        banners.add(
          EditorialStatusBanner(
            tone: EditorialBannerTone.warn,
            message:
                '$prefix模型输出达到单次上限（${failedTask.outputLimitError!.limit} Token），已保留原有内容。',
            actionLabel: '调整输出上限',
            onAction: _openOutputLimitSettings,
          ),
        );
      } else if (failedTask.budgetExceeded) {
        banners.add(
          EditorialStatusBanner(
            tone: EditorialBannerTone.warn,
            message: '$prefix已达到配置的 AI Token 预算上限，原有内容已保留。',
            actionLabel: '预算设置',
            onAction: widget.onOpenSettings,
          ),
        );
      } else if (failedTask.errorText.isNotEmpty) {
        banners.add(
          EditorialStatusBanner(
            tone: EditorialBannerTone.danger,
            message: '$prefix${DiagnosticText.redact(failedTask.errorText)}',
            actionLabel: '重试',
            onAction: onRetry,
          ),
        );
      }
    }

    appendTaskFailure(task, onRetry: _triggerDailyRun);
    if (yesterdayTask != null &&
        yesterdayTask.id != task?.id &&
        !_yesterdaySlipDismissedToday) {
      appendTaskFailure(
        yesterdayTask,
        onRetry: _triggerYesterdayRecapFromToday,
        prefix: '昨日回顾：',
      );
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
    final hasFootprint =
        _pastDayLocalStats.footprints.isNotEmpty ||
        _discoveryDates.contains(dateKey) ||
        recap != null;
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
        showFreshRequest: _showFreshRequest,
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
            streamingRecap: dailyTask?.streamingRecap,
            streamingActiveSection: dailyTask?.streamingActiveSection,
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
              daily: DailyPeekContext(
                tid,
                title,
                bid,
                edition: dateKey,
                transient: running,
                origin:
                    !running &&
                        (recap?.missed.any(
                              (e) => e.threadId == tid && e.isSerendipity,
                            ) ??
                            false)
                    ? ReadOrigin.dailySerendipity
                    : ReadOrigin.dailyBrief,
              ),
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
            showFreshRequest: _showFreshRequest,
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
