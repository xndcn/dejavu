import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

import '../reader/image_reading_widgets.dart';
import '../../core/deferred_work.dart';
import '../../core/ai_task_orchestrator.dart';
import '../../core/external_ai_handoff.dart';
import '../../core/providers.dart';
import '../../core/settings_state.dart';
import '../debug/debug_ai_run_inspector.dart';
import '../reader/thread_reader_pane.dart';
import '../settings/settings_subpages.dart' show AiEngineSettingsPage;
import '../../core/forum_link_router.dart';
import 'ai_studio_ui_bridge.dart';
import 'ai_task_companion_widgets.dart';
import 'external_ai_handoff_widgets.dart';
import 'markdown_editorial_view.dart';
import 'streaming_markdown.dart';

enum AiStudioTab { summary, qa }

/// Dockable 3rd-pane (desktop) & architectural 3-detent sheet (mobile) AI Studio:
/// - Mode 1: **脉络总结** with compact underline lens rail, optical-B hairline,
///   frameless live step ledger, summary-generated vertical followups, and
///   bottom single-line Bridge α direct-ask bar.
/// - Mode 2: **追问本帖** interactive multi-turn grounded Q&A with turn-top
///   pinning, intent-aware live-edge scroll, docked click-to-lock citation bar,
///   vertical followup list (keyboard-aware), and docked two-row auto-grow
///   composer with morphing action slot.
class ThreadSummaryPanel extends ConsumerStatefulWidget {
  const ThreadSummaryPanel({
    required this.selection,
    required this.onLocatePost,
    required this.onOpenSettings,
    super.key,
    this.onClose,
    this.scrollController,
    this.providerBuilder,
    this.initialTab = AiStudioTab.summary,
    this.initialSummaryMode,
    this.initialFocusedPostId,
    this.initialFocusedFloor,
    this.initialQuestion,
  });

  final ThreadSelection selection;
  final ValueChanged<String> onLocatePost;
  final VoidCallback onOpenSettings;
  final VoidCallback? onClose;
  final ScrollController? scrollController;
  final LlmProviderBuilder? providerBuilder;
  final AiStudioTab initialTab;
  final SummaryMode? initialSummaryMode;
  final String? initialFocusedPostId;
  final int? initialFocusedFloor;
  final String? initialQuestion;
  @override
  ConsumerState<ThreadSummaryPanel> createState() => _ThreadSummaryPanelState();
}

class _ThreadSummaryPanelState extends ConsumerState<ThreadSummaryPanel>
    with WidgetsBindingObserver {
  AiStudioTab _activeTab = AiStudioTab.summary;

  // Summary state (cached per lens mode so switching lenses preserves old results)
  final Map<SummaryMode, StoredSummary> _cachedByMode =
      <SummaryMode, StoredSummary>{};
  StoredSummary? get _cached {
    final exact = _cachedByMode[_mode];
    if (exact != null) return exact;
    final visible = ref.read(boardIntelligenceProvider).lenses(_boardId);
    final archivedDisabled = _cachedByMode.values
        .where((s) => !visible.contains(s.mode))
        .toList();
    if (_cachedByMode.length == archivedDisabled.length &&
        archivedDisabled.isNotEmpty) {
      return archivedDisabled.first;
    }
    return null;
  }

  SummaryMode _mode = SummaryMode.standard;
  bool _modeChosenByUser = false;
  final ScrollController _lensScrollController = ScrollController();
  final Map<SummaryMode, GlobalKey> _lensTabKeys = <SummaryMode, GlobalKey>{};
  bool _lensCanScrollLeft = false;
  bool _lensCanScrollRight = false;
  String? _resolvedBoard;
  String? get _boardId {
    final selected = widget.selection.boardId;
    return selected == null || selected.isEmpty ? _resolvedBoard : selected;
  }

  void _rememberLens(SummaryMode mode) {
    final tid = widget.selection.threadId;
    if (ref.read(threadSummarySelectedLensProvider)[tid] == mode) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.selection.threadId != tid) return;
      ref.read(threadSummarySelectedLensProvider.notifier).select(tid, mode);
    });
  }

  SummaryMode _resolveInitialMode() {
    final explicit = widget.initialSummaryMode;
    if (explicit != null) {
      _modeChosenByUser = true;
      return explicit;
    }
    final remembered = ref.read(
      threadSummarySelectedLensProvider,
    )[widget.selection.threadId];
    if (remembered != null) {
      _modeChosenByUser = true;
      return remembered;
    }
    final running = ref
        .read(aiTaskOrchestratorProvider)
        .runningTaskForThread(widget.selection.threadId);
    if (running != null &&
        running.kind == AiTaskKind.threadSummary &&
        running.targetRoute.summaryMode != null) {
      _modeChosenByUser = true;
      return running.targetRoute.summaryMode!;
    }
    _modeChosenByUser = false;
    return _defaultModeForBoard(_boardId);
  }

  Future<void> _resolveBoard() async {
    if (_boardId?.isNotEmpty == true) return;
    final id = widget.selection.threadId;
    final meta = await ref.read(forumRepositoryProvider).cachedThread(id);
    if (!mounted ||
        id != widget.selection.threadId ||
        _boardId?.isNotEmpty == true ||
        meta == null ||
        meta.boardId.isEmpty) {
      return;
    }
    setState(() {
      _resolvedBoard = meta.boardId;
      if (!_modeChosenByUser) {
        _mode = _defaultModeForBoard(_boardId);
      }
    });
  }

  bool _loadingCache = true;
  StoredThreadQaSession? _session;
  StreamSubscription<Object?>? _updates;
  int _loadVersion = 0;
  int _newQaFloors = 0;

  Future<void> _inspectNewFloors() async {
    final id = widget.selection.threadId;
    final session = _session;
    final counts = await ref
        .read(forumRepositoryProvider)
        .cachedFloorCounts(id, after: session?.coveredUntilSortKey ?? 0);
    if (!mounted ||
        id != widget.selection.threadId ||
        !identical(session, _session)) {
      return;
    }
    setState(() {
      _highestKnownSortKey = counts.highest;
      _loadedPostsCount = counts.count;
      _newQaFloors = counts.newFloors;
    });
  }

  Future<void> _inspectPrompt() async {
    final mode = _mode;
    final cached = _cachedByMode[mode];
    if (cached == null) {
      if (mounted && _currentHash != null) {
        setState(() => _currentHash = null);
      }
      return;
    }
    final registry = _prompts;
    if (registry.forMode(cached.mode) == null) return;
    final prompt = await registry.resolveMode(
      cached.mode,
      variables: {'board_name': _boardName},
    );
    if (mounted && _mode == mode && identical(cached, _cachedByMode[mode])) {
      setState(() => _currentHash = prompt.promptHash);
    }
  }

  GlobalKey _keyForLens(SummaryMode mode) => _lensTabKeys.putIfAbsent(
    mode,
    () => GlobalKey(debugLabel: 'lens_${mode.name}'),
  );

  void _updateLensScrollFades() {
    if (!_lensScrollController.hasClients) return;
    final pos = _lensScrollController.position;
    final left = pos.pixels > 2;
    final right = pos.pixels < pos.maxScrollExtent - 2;
    if (left != _lensCanScrollLeft || right != _lensCanScrollRight) {
      setState(() {
        _lensCanScrollLeft = left;
        _lensCanScrollRight = right;
      });
    }
  }

  void _scrollActiveLensIntoView({bool animated = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _updateLensScrollFades();
      final key = _lensTabKeys[_mode];
      final ctx = key?.currentContext;
      if (ctx == null) return;
      final reduce = MediaQuery.disableAnimationsOf(context);
      unawaited(
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.5,
          duration: (!animated || reduce)
              ? Duration.zero
              : const Duration(milliseconds: 200),
          curve: DejavuMotion.standardCurve,
        ),
      );
    });
  }

  int? _editing;
  String? _currentHash;
  PromptRegistry get _prompts => ref
      .read(boardIntelligenceProvider)
      .prompts(store: ref.read(promptOverrideStoreProvider));
  String get _boardName => ref.read(boardCatalogProvider).label(_boardId);

  void _applySession(StoredThreadQaSession? session) {
    _session = session;
    _newQaFloors = 0;
    _qaTurns
      ..clear()
      ..addAll(session?.turns ?? []);
    _qaPostIdsBySeq = session?.postIdsBySequence ?? {};
    _editing = null;
  }

  Widget _buildLedger({
    required AiStepLedgerSnapshot? ledger,
    required AiStageProgress fallbackProgress,
    required bool running,
    required VoidCallback onStop,
    required void Function(String toolName) onSkipTool,
    int? liveElapsedMs,
    Key? key,
  }) {
    final phase = ledger != null
        ? mapAiRunPhase(ledger.phase)
        : (running
              ? EditorialAiProgressPhase.tooling
              : EditorialAiProgressPhase.completed);
    final steps = ledger != null && ledger.steps.isNotEmpty
        ? mapAiStepEntries(ledger.steps)
        : <EditorialLiveStep>[
            EditorialLiveStep(
              id: 'stage_${fallbackProgress.stepIndex}',
              title: fallbackProgress.title,
              detail: fallbackProgress.detail,
              status: running
                  ? EditorialStepStatus.running
                  : EditorialStepStatus.done,
            ),
          ];
    final headline =
        ledger?.headline != null && ledger!.headline!.trim().isNotEmpty
        ? ledger.headline!
        : fallbackProgress.title;
    final receipt = ledger?.buildReceiptSummary() ?? '';
    return EditorialLiveStepLedger(
      thumbnailBuilder: ReadingThumbnail.new,
      key: key,
      phase: phase,
      headline: headline,
      steps: steps,
      elapsedMs: liveElapsedMs ?? ledger?.elapsedMs ?? 0,
      receiptSummary: receipt,
      effortLabel: ledger?.effortLabel,
      onStop: running ? onStop : null,
      onSkipTool: running ? onSkipTool : null,
    );
  }

  LlmReasoningEffort? _summaryEffortOverride;
  LlmReasoningEffort? _qaEffortOverride;
  final Map<SummaryMode, LlmReasoningEffort> _lastGeneratedSummaryEffortByMode =
      <SummaryMode, LlmReasoningEffort>{};

  LlmReasoningEffort _effectiveSummaryEffort(AppSettings settings) =>
      _summaryEffortOverride ?? settings.llmReasoningEffort;

  LlmReasoningEffort _effectiveQaEffort(AppSettings settings) =>
      _qaEffortOverride ?? settings.llmReasoningEffort;

  final Map<SummaryMode, LlmUsage> _lastUsageByMode = <SummaryMode, LlmUsage>{};
  String? _localErrorMessage;
  String? _concurrencyNotice;
  final Set<SummaryMode> _dismissedSummaryLimitModes = <SummaryMode>{};
  bool _dismissedQaLimit = false;
  int _loadedPostsCount = 0;
  int _estimatedHandoffChars = 0;
  IdleTask? _handoffEstimateTask;
  int _highestKnownSortKey = 0;
  bool _handoffBusy = false;
  String? _handoffNotice;
  Timer? _handoffNoticeTimer;

  // Bridge α (Summary bottom direct-ask input)
  final TextEditingController _bridgeController = TextEditingController();
  bool _bridgeHasText = false;

  // Grounded Q&A ("追问本帖") state
  final TextEditingController _qaController = TextEditingController();
  final FocusNode _qaInputFocusNode = FocusNode();
  bool _qaInputFocused = false;
  bool _qaHasText = false;
  final ScrollController _internalQaScrollController = ScrollController();
  final ScrollController _internalSummaryScrollController = ScrollController();
  ScrollController get _summaryScrollController =>
      widget.scrollController ?? _internalSummaryScrollController;
  ScrollController get _qaScrollController =>
      widget.scrollController ?? _internalQaScrollController;
  final GlobalKey _activeTurnKey = GlobalKey(debugLabel: 'qa_active_turn');
  bool _qaUserDetached = false;
  bool _qaPinnedToActiveTurn = false;
  double _lastKeyboardBottom = 0;

  // Docked Click-to-Lock Citation Bar (zero hover interference inside sidebar)
  EditorialCitationData? _lockedCitation;

  final List<ThreadQaTurn> _qaTurns = <ThreadQaTurn>[];
  Map<int, String> _qaPostIdsBySeq = const <int, String>{};
  Map<String, Post> _postIndexById = const <String, Post>{};
  AiTextBuffer? _attachedQaBuffer;
  String? _focusedPostId;
  int? _focusedFloor;
  AiImageTarget? _imageFocus;

  int? _copiedTurnIndex;
  bool _copiedSummary = false;
  Timer? _copyFeedbackTimer;

  String _summaryTaskIdFor(SummaryMode mode) =>
      AiTaskOrchestrator.threadSummaryKey(
        widget.selection.threadId,
        mode: mode,
      );
  String get _qaTaskId =>
      AiTaskOrchestrator.threadQaKey(widget.selection.threadId);
  String get _followupsTaskId =>
      AiTaskOrchestrator.threadFollowupsKey(widget.selection.threadId);

  AiManagedTask? _summaryTaskForMode(AiOrchestratorState s, SummaryMode mode) =>
      s.summaryTaskForThread(widget.selection.threadId, mode);
  AiManagedTask? _qaTaskOf(AiOrchestratorState s) => s.taskById(_qaTaskId);
  AiManagedTask? _followupsTaskOf(AiOrchestratorState s) =>
      s.taskById(_followupsTaskId);
  bool get _isQaGenerating {
    final s = ref.read(aiTaskOrchestratorProvider);
    return (_qaTaskOf(s)?.isRunning ?? false) ||
        (_followupsTaskOf(s)?.isRunning ?? false);
  }

  void _syncQaBufferListener(AiTextBuffer? next) {
    if (identical(_attachedQaBuffer, next)) return;
    _attachedQaBuffer?.removeListener(_onQaStreamChunk);
    _attachedQaBuffer = next;
    _attachedQaBuffer?.addListener(_onQaStreamChunk);
  }

  void _markCopied({int? turnIndex, bool summary = false}) {
    _copyFeedbackTimer?.cancel();
    setState(() {
      _copiedTurnIndex = turnIndex;
      _copiedSummary = summary;
    });
    _copyFeedbackTimer = Timer(const Duration(milliseconds: 1600), () {
      if (!mounted) return;
      setState(() {
        _copiedTurnIndex = null;
        _copiedSummary = false;
      });
    });
  }

  void _onQaTextChanged() {
    final has = _qaController.text.trim().isNotEmpty;
    if (has != _qaHasText && mounted) {
      setState(() => _qaHasText = has);
    }
  }

  void _onQaFocusChanged() {
    final focused = _qaInputFocusNode.hasFocus;
    if (focused != _qaInputFocused && mounted) {
      setState(() => _qaInputFocused = focused);
    }
  }

  /// Ensures the compact single-row header fits cleanly even at narrow widths
  /// with large text scale, while keeping the switcher and actions single-line
  /// on normal desktop/phone widths.
  Widget _buildHeaderWrap({
    required Widget switcher,
    required Widget trailingActions,
  }) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 6,
    runSpacing: 4,
    children: <Widget>[switcher, trailingActions],
  );

  void _onBridgeTextChanged() {
    final has = _bridgeController.text.trim().isNotEmpty;
    if (has != _bridgeHasText && mounted) {
      setState(() => _bridgeHasText = has);
    }
  }

  void _onQaStreamChunk() {
    if (!mounted || !_isQaGenerating || _qaUserDetached) return;
    // Once streaming overflows the active turn viewport, gently keep live edge
    // in view without yanking text away while it still fits on screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_isQaGenerating || _qaUserDetached) return;
      final ctrl = _qaScrollController;
      if (!ctrl.hasClients) return;
      final turnCtx = _activeTurnKey.currentContext;
      if (turnCtx == null) return;
      final turnBox = turnCtx.findRenderObject() as RenderBox?;
      if (turnBox == null || !turnBox.hasSize) return;
      final viewport = ctrl.position.viewportDimension;
      // Only start live-edge bottom following once the active turn itself
      // approaches the viewport height.
      if (turnBox.size.height > viewport - 36) {
        final max = ctrl.position.maxScrollExtent;
        if (max - ctrl.offset > 8) {
          ctrl.jumpTo(max);
        }
      }
    });
  }

  void _pinActiveTurnToTop() {
    _qaUserDetached = false;
    _qaPinnedToActiveTurn = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctrl = _qaScrollController;
      if (!ctrl.hasClients) return;
      final turnCtx = _activeTurnKey.currentContext;
      if (turnCtx == null) return;
      final reduce = MediaQuery.disableAnimationsOf(context);
      unawaited(
        Scrollable.ensureVisible(
          turnCtx,
          alignment: 0.0,
          duration: reduce ? Duration.zero : const Duration(milliseconds: 240),
          curve: DejavuMotion.standardCurve,
        ),
      );
    });
  }

  void _scrollQaToBottom({bool animated = true}) {
    final ctrl = _qaScrollController;
    if (!ctrl.hasClients) return;
    final target = ctrl.position.maxScrollExtent;
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (!animated || reduce) {
      ctrl.jumpTo(target);
    } else {
      unawaited(
        ctrl.animateTo(
          target,
          duration: const Duration(milliseconds: 220),
          curve: DejavuMotion.standardCurve,
        ),
      );
    }
    if (_qaUserDetached && mounted) {
      setState(() => _qaUserDetached = false);
    }
  }

  bool _handleQaScrollNotification(ScrollNotification notification) {
    final metrics = notification.metrics;
    if (metrics.axis != Axis.vertical) return false;
    final distanceFromBottom = metrics.maxScrollExtent - metrics.pixels;

    if (notification is UserScrollNotification) {
      // User manually dragged upward to inspect history -> detach auto-follow.
      if (distanceFromBottom > 48 && !_qaUserDetached) {
        setState(() {
          _qaUserDetached = true;
          _qaPinnedToActiveTurn = false;
        });
      }
    } else if (notification is ScrollUpdateNotification) {
      final isUserScroll =
          notification.dragDetails != null ||
          (notification.scrollDelta != null && notification.scrollDelta! < -2);
      if (isUserScroll && distanceFromBottom > 48) {
        if (!_qaUserDetached) {
          setState(() {
            _qaUserDetached = true;
            _qaPinnedToActiveTurn = false;
          });
        }
      } else if (_qaUserDetached && distanceFromBottom <= 24) {
        setState(() => _qaUserDetached = false);
      }
    }
    return false;
  }

  AiTaskOrchestrator? _orchestrator;

  @override
  void initState() {
    super.initState();
    _orchestrator = ref.read(aiTaskOrchestratorProvider.notifier);
    WidgetsBinding.instance.addObserver(this);
    _qaController.addListener(_onQaTextChanged);
    _qaInputFocusNode.addListener(_onQaFocusChanged);
    _bridgeController.addListener(_onBridgeTextChanged);
    _lensScrollController.addListener(_updateLensScrollFades);
    _updates = ref.read(forumRepositoryProvider).db.tableUpdates().listen((
      events,
    ) {
      if (!mounted) return;
      if (events.any((e) => e.table == 'thread_meta')) {
        unawaited(_resolveBoard());
      }
      if (events.any((e) => e.table == 'thread_page')) {
        unawaited(_inspectNewFloors());
      }
      if (events.any((e) => e.table == 'ai_prompt_override')) {
        unawaited(_inspectPrompt());
      }
    });
    _activeTab = widget.initialTab;
    _imageFocus = null;
    _focusedPostId = widget.initialFocusedPostId;
    _focusedFloor = widget.initialFocusedFloor;
    if (widget.initialQuestion != null && widget.initialQuestion!.isNotEmpty) {
      _qaController.text = widget.initialQuestion!;
      _qaHasText = _qaController.text.trim().isNotEmpty;
    }
    _mode = _resolveInitialMode();
    unawaited(_loadCachedAndInspectPosts());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final orch = ref.read(aiTaskOrchestratorProvider.notifier);
      orch.markThreadTasksRead(widget.selection.threadId);
      orch.updateActiveViewContext(
        AiActiveViewContext(
          navTab: ref.read(activeNavTabProvider),
          onThreadRoute: ref.read(mobileThreadAiSheetOpenProvider) != null,
          activeThreadId: widget.selection.threadId,
          threadStudioOpen: true,
        ),
      );
    });
  }

  @override
  void didUpdateWidget(covariant ThreadSummaryPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selection.threadId != widget.selection.threadId) {
      // NEVER cancel orchestrator AI tasks when switching threads!
      _syncQaBufferListener(null);
      _lastGeneratedSummaryEffortByMode.clear();
      _lastUsageByMode.clear();
      _lockedCitation = null;
      _qaUserDetached = false;
      _qaPinnedToActiveTurn = false;
      _resolvedBoard = null;
      _mode = _resolveInitialMode();
      _activeTab = widget.initialTab;
      _cachedByMode.clear();
      _currentHash = null;
      _localErrorMessage = null;
      _concurrencyNotice = null;
      _dismissedSummaryLimitModes.clear();
      _dismissedQaLimit = false;
      _applySession(null);
      _qaPostIdsBySeq = const <int, String>{};
      _imageFocus = null;
      _focusedPostId = widget.initialFocusedPostId;
      _focusedFloor = widget.initialFocusedFloor;
      _qaController.text = widget.initialQuestion ?? '';
      _qaHasText = _qaController.text.trim().isNotEmpty;
      _bridgeController.clear();
      _bridgeHasText = false;
      unawaited(_loadCachedAndInspectPosts());
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref
            .read(aiTaskOrchestratorProvider.notifier)
            .markThreadTasksRead(widget.selection.threadId);
      });
    } else if (oldWidget.selection.boardId != widget.selection.boardId) {
      _resolvedBoard = null;
      if (!_modeChosenByUser) {
        _mode = _defaultModeForBoard(_boardId);
      }
      unawaited(_loadCachedAndInspectPosts());
    }
  }

  @override
  void didChangeMetrics() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    // NEVER cancel orchestrator AI tasks on dispose — tasks continue running
    // when collapsing the mobile sheet or desktop side pane!
    final tid = widget.selection.threadId;
    final orch = _orchestrator;
    if (orch != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        orch.notifyThreadStudioClosed(tid);
      });
    }
    WidgetsBinding.instance.removeObserver(this);
    _copyFeedbackTimer?.cancel();
    _handoffNoticeTimer?.cancel();
    _handoffEstimateTask?.cancel();
    _updates?.cancel();
    _syncQaBufferListener(null);
    _qaController.removeListener(_onQaTextChanged);
    _qaController.dispose();
    _qaInputFocusNode.removeListener(_onQaFocusChanged);
    _qaInputFocusNode.dispose();
    _bridgeController.removeListener(_onBridgeTextChanged);
    _bridgeController.dispose();
    _lensScrollController.removeListener(_updateLensScrollFades);
    _lensScrollController.dispose();
    _internalSummaryScrollController.dispose();
    _internalQaScrollController.dispose();
    super.dispose();
  }

  SummaryMode _defaultModeForBoard(String? boardId) {
    return ref.read(boardIntelligenceProvider).defaultLens(boardId);
  }

  Future<void> _loadCachedAndInspectPosts() async {
    final version = ++_loadVersion;
    setState(() => _loadingCache = true);
    final repo = ref.read(forumRepositoryProvider);
    final summaryStore = ref.read(summaryStoreProvider);
    final threadId = widget.selection.threadId;
    final qaStore = ref.read(threadQaStoreProvider);
    await _resolveBoard();
    if (!mounted || version != _loadVersion) return;
    final registry = _prompts, board = _boardName;
    final allCached = await summaryStore.loadAll(repo.siteId, threadId);
    final session = await qaStore.load(repo.siteId, threadId);
    final lenses = ref.read(boardIntelligenceProvider).lenses(_boardId);
    final nextByMode = <SummaryMode, StoredSummary>{
      for (final s in allCached) s.mode: s,
    };
    final modeBeforeLoad = _mode;
    final chosenBeforeLoad = _modeChosenByUser;
    var targetMode = modeBeforeLoad;
    if (!lenses.contains(targetMode)) {
      if (allCached.isNotEmpty) {
        final visibleCached = allCached.where((s) => lenses.contains(s.mode));
        targetMode = visibleCached.isNotEmpty
            ? visibleCached.first.mode
            : _defaultModeForBoard(_boardId);
      } else {
        targetMode = _defaultModeForBoard(_boardId);
      }
    } else if (!chosenBeforeLoad &&
        !nextByMode.containsKey(targetMode) &&
        allCached.isNotEmpty) {
      final visibleCached = allCached.where((s) => lenses.contains(s.mode));
      if (visibleCached.isNotEmpty) {
        targetMode = visibleCached.first.mode;
      }
    }
    final activeCached = nextByMode[targetMode];
    final promptMode = activeCached?.mode ?? targetMode;
    final prompt = registry.forMode(promptMode) == null
        ? null
        : await registry.resolveMode(
            promptMode,
            variables: {'board_name': board},
          );
    // Citation chips need floor numbers before the cached summary paints,
    // so the index stays on this path, built from the overview read: no
    // raw HTML, no reparse, background decode.
    final cachedPosts = await repo.loadCachedThreadOutlinePosts(threadId);
    if (!mounted ||
        version != _loadVersion ||
        threadId != widget.selection.threadId) {
      return;
    }
    final userSwitchedDuringLoad = _mode != modeBeforeLoad;
    final resolvedMode = userSwitchedDuringLoad ? _mode : targetMode;
    setState(() {
      _applySession(session);
      _currentHash = userSwitchedDuringLoad ? null : prompt?.promptHash;
      _loadingCache = false;
      _cachedByMode
        ..clear()
        ..addAll(nextByMode);
      _mode = resolvedMode;
      _loadedPostsCount = cachedPosts.length;
      _highestKnownSortKey = cachedPosts.isEmpty ? 0 : cachedPosts.last.sortKey;
      _postIndexById = <String, Post>{for (final p in cachedPosts) p.id: p};
      _newQaFloors = session == null
          ? 0
          : cachedPosts
                .where((p) => p.sortKey > session.coveredUntilSortKey)
                .length;
    });
    _scrollActiveLensIntoView(animated: false);
    if (userSwitchedDuringLoad) {
      unawaited(_inspectPrompt());
    }
    _scheduleHandoffEstimate(cachedPosts, version);
  }

  /// The handoff size compresses every floor; only a secondary stat needs
  /// it, so it waits for an idle moment after the summary paints.
  void _scheduleHandoffEstimate(List<Post> posts, int version) {
    _handoffEstimateTask?.cancel();
    _handoffEstimateTask = runWhenIdle(() {
      if (!mounted || version != _loadVersion) return;
      setState(
        () => _estimatedHandoffChars = _estimateCachedHandoffChars(posts),
      );
    }, debugLabel: 'handoff estimate');
  }

  void _showHandoffNotice(String? message) {
    _handoffNoticeTimer?.cancel();
    if (message == null || message.trim().isEmpty) return;
    setState(() => _handoffNotice = message.trim());
    _handoffNoticeTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _handoffNotice = null);
    });
  }

  int _estimateCachedHandoffChars(List<Post> posts) {
    final active = posts.where((p) => !p.isDeleted).toList();
    if (active.isEmpty) return 0;
    // Matches PostCompressor output length + ~260 chars instruction header.
    final compressed = PostCompressor.compress(active).joinUnits();
    return compressed.length + 260;
  }

  ExternalAiAppTarget? _resolvePreferredExternalTarget(
    AppSettings settings,
    List<ExternalAiAppTarget> installed,
  ) {
    if (installed.isEmpty) return null;
    if (settings.lastExternalAiPackage.isNotEmpty) {
      for (final app in installed) {
        if (app.packageName == settings.lastExternalAiPackage) {
          return app;
        }
      }
    }
    return installed.first;
  }

  String _primaryExternalSummaryLabel({
    required bool supportsAndroid,
    required ExternalAiAppTarget? preferred,
    required bool overLimit,
  }) {
    if (supportsAndroid) {
      return preferred != null ? '发送到 ${preferred.displayName}' : '发送给外部 AI';
    }
    return overLimit ? '导出 .md 给外部 AI' : '复制结构化 Prompt';
  }

  String _primaryExternalFloorLabel({
    required bool supportsAndroid,
    required ExternalAiAppTarget? preferred,
    required int? floor,
  }) {
    final floorTag = floor != null ? '#$floor 楼' : '本楼';
    if (supportsAndroid) {
      return preferred != null
          ? '发 $floorTag到 ${preferred.displayName}'
          : '发 $floorTag给外部 AI';
    }
    return '复制 $floorTag解读 Prompt';
  }

  Future<void> _sendToExternalAi({
    required ExternalHandoffKind kind,
    ExternalAiSheetChoice? explicitChoice,
  }) async {
    if (_handoffBusy) return;
    final bridge = ref.read(externalAiHandoffBridgeProvider);
    final supportsAndroid = bridge.supportsAndroidIntentShare;
    final installed =
        ref.read(installedExternalAiTargetsProvider).asData?.value ??
        await bridge.listInstalledAiTargets();
    if (!mounted) return;
    final settings = ref.read(appSettingsProvider);
    final preferred = _resolvePreferredExternalTarget(settings, installed);

    setState(() {
      _handoffBusy = true;
      _localErrorMessage = null;
    });

    final token = LlmCancelToken();
    try {
      final repo = ref.read(forumRepositoryProvider);
      final (:title, :posts) = await _resolveThreadPosts(token, (_) {});
      if (!mounted) return;
      final activePosts = posts.where((p) => !p.isDeleted).toList();
      if (activePosts.isEmpty) {
        setState(() => _localErrorMessage = '当前帖子尚无可用于外发的楼层内容');
        return;
      }

      late final ExternalHandoffPayload payload;
      if (kind == ExternalHandoffKind.threadSummary) {
        payload = await ExternalHandoffBuilder.buildThreadSummary(
          threadId: widget.selection.threadId,
          threadTitle: title,
          posts: activePosts,
          mode: _mode,
          prompts: _prompts,
          boardName: _boardName,
        );
      } else {
        final focusId = _focusedPostId;
        if (focusId == null || !activePosts.any((p) => p.id == focusId)) {
          setState(() => _localErrorMessage = '未找到当前聚焦楼层内容，请重新选择楼层');
          return;
        }
        payload = await ExternalHandoffBuilder.buildSingleFloor(
          threadId: widget.selection.threadId,
          threadTitle: title,
          posts: activePosts,
          focusedPostId: focusId,
          focusedFloor: _focusedFloor,
          question: _qaController.text.trim().isNotEmpty
              ? _qaController.text.trim()
              : null,
          existingPostIdsBySequence: _qaPostIdsBySeq,
          prompts: _prompts,
          boardName: _boardName,
        );
      }

      late final ExternalHandoffDispatchMode dispatchMode;
      ExternalAiAppTarget? targetApp;

      switch (explicitChoice) {
        case ChooseInstalledAiTarget(:final target):
          dispatchMode = ExternalHandoffDispatchMode.androidShare;
          targetApp = target;
        case ChooseSystemShareSheet():
          dispatchMode = ExternalHandoffDispatchMode.androidShare;
          targetApp = null;
        case ChooseCopyPromptOnly():
          dispatchMode = ExternalHandoffDispatchMode.copyOnly;
          targetApp = null;
        case ChooseExportMarkdownDesktop():
          dispatchMode = ExternalHandoffDispatchMode.desktopExportMarkdown;
          targetApp = null;
        case null:
          if (supportsAndroid) {
            dispatchMode = ExternalHandoffDispatchMode.androidShare;
            targetApp = preferred;
          } else {
            dispatchMode = payload.usesMarkdownFile
                ? ExternalHandoffDispatchMode.desktopExportMarkdown
                : ExternalHandoffDispatchMode.copyOnly;
            targetApp = null;
          }
      }

      final result = await ref
          .read(externalAiHandoffProvider.notifier)
          .dispatch(
            siteId: repo.siteId,
            threadId: widget.selection.threadId,
            payload: payload,
            dispatchMode: dispatchMode,
            targetApp: targetApp,
          );
      if (!mounted) return;
      if (result.dispatched) {
        _estimatedHandoffChars = payload.charCount;
        _loadedPostsCount = activePosts.length;
        _showHandoffNotice(result.notice);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _localErrorMessage = '外发准备失败，请重试或选择仅复制 Prompt');
      }
    } finally {
      if (mounted) {
        setState(() => _handoffBusy = false);
      }
    }
  }

  Future<void> _openExternalTargetPicker({
    required ExternalHandoffKind kind,
  }) async {
    final bridge = ref.read(externalAiHandoffBridgeProvider);
    final supportsAndroid = bridge.supportsAndroidIntentShare;
    final installed =
        ref.read(installedExternalAiTargetsProvider).asData?.value ??
        await bridge.listInstalledAiTargets();
    if (!mounted) return;
    final settings = ref.read(appSettingsProvider);
    final preferred = _resolvePreferredExternalTarget(settings, installed);
    final floorCount = _loadedPostsCount > 0 ? _loadedPostsCount : 1;
    final charCount = _estimatedHandoffChars;

    final choice = await showExternalAiTargetSheet(
      context: context,
      supportsAndroidIntentShare: supportsAndroid,
      installedTargets: installed,
      selectedPackageName: preferred?.packageName ?? '',
      floorCount: floorCount,
      charCount: charCount,
    );
    if (choice == null || !mounted) return;
    await _sendToExternalAi(kind: kind, explicitChoice: choice);
  }

  void _cancelGeneration({SummaryMode? mode}) {
    final target = mode ?? _mode;
    final task = _summaryTaskForMode(
      ref.read(aiTaskOrchestratorProvider),
      target,
    );
    final taskId = task?.id ?? _summaryTaskIdFor(target);
    ref.read(aiTaskOrchestratorProvider.notifier).cancel(taskId);
  }

  void _cancelQaGeneration() {
    final orchestrator = ref.read(aiTaskOrchestratorProvider.notifier);
    orchestrator.cancel(_qaTaskId);
    orchestrator.cancel(_followupsTaskId);
  }

  void _handleStartResult(AiTaskStartResult res) {
    if (res.status == AiTaskStartStatus.concurrencyFull) {
      setState(() {
        _concurrencyNotice = res.message;
        _localErrorMessage = null;
      });
    } else if (res.status == AiTaskStartStatus.unconfigured) {
      setState(() {
        _localErrorMessage = res.message ?? '请先在设置中配置兼容 OpenAI 的模型端点与模型名';
        _concurrencyNotice = null;
      });
    } else {
      setState(() {
        _localErrorMessage = null;
        _concurrencyNotice = null;
      });
    }
  }

  Future<({String title, List<Post> posts})> _resolveThreadPosts(
    LlmCancelToken token,
    ProgressCallback report,
  ) async {
    final readerHandle = ref.read(readerKeyboardHandleProvider);
    final repo = ref.read(forumRepositoryProvider);
    final threadId = widget.selection.threadId;
    String title = widget.selection.initialTitle ?? '未命名帖子';
    List<Post> posts;

    final activeReader = readerHandle.currentSnapshot?.call();
    if (readerHandle.loadAllPosts != null &&
        (activeReader == null || activeReader.threadId == threadId)) {
      final loaded = await readerHandle.loadAllPosts!(
        cancelToken: token,
        onPage: (p, n) {
          if (mounted && !token.isCancelled) {
            report(
              AiStageProgress(
                stepIndex: 1,
                totalSteps: 2,
                fraction: .5 * (p - 1) / n,
                title: '加载全帖楼层',
                detail: '正在获取第 $p/$n 页',
              ),
            );
          }
        },
      );
      title = loaded.title;
      posts = loaded.posts.where((p) => !p.isDeleted).toList();
    } else {
      posts = await repo.loadCachedThreadPosts(threadId);
    }

    if (mounted && widget.selection.threadId == threadId && posts.isNotEmpty) {
      _postIndexById = <String, Post>{for (final p in posts) p.id: p};
    }
    return (title: title, posts: posts);
  }

  Future<void> _generate({required bool forceRegenerate}) async {
    final settings = ref.read(appSettingsProvider);
    final effectiveEffort = _effectiveSummaryEffort(settings);
    final targetMode = _mode;
    _modeChosenByUser = true;
    _rememberLens(targetMode);
    setState(() {
      _dismissedSummaryLimitModes.remove(targetMode);
      _localErrorMessage = null;
      _concurrencyNotice = null;
    });
    final res = ref
        .read(aiTaskOrchestratorProvider.notifier)
        .startThreadSummary(
          threadId: widget.selection.threadId,
          threadTitle: widget.selection.initialTitle,
          boardId: _boardId,
          mode: targetMode,
          forceRegenerate: forceRegenerate,
          effort: effectiveEffort,
          providerBuilder: widget.providerBuilder,
        );
    _handleStartResult(res);
  }

  Future<void> _askQuestion(
    String rawQuestion, {
    int? index,
    bool refresh = false,
  }) async {
    final question = rawQuestion.trim();
    if (question.isEmpty || _isQaGenerating || _loadingCache) return;

    final settings = ref.read(appSettingsProvider);
    final effectiveEffort = _effectiveQaEffort(settings);
    setState(() {
      _activeTab = AiStudioTab.qa;
      _dismissedQaLimit = false;
      _lockedCitation = null;
      _localErrorMessage = null;
      _concurrencyNotice = null;
    });

    if (refresh) {
      final res = ref
          .read(aiTaskOrchestratorProvider.notifier)
          .startThreadFollowupsRefresh(
            threadId: widget.selection.threadId,
            threadTitle: widget.selection.initialTitle,
            boardId: _boardId,
            summaryMd: _cached?.summaryMd ?? '',
            recentTurnCount: _qaTurns.length,
            providerBuilder: widget.providerBuilder,
          );
      _handleStartResult(res);
      return;
    }

    final focusId = _focusedPostId;
    final focusFloor = _focusedFloor;
    final turnIdx = index ?? _editing;
    final res = ref
        .read(aiTaskOrchestratorProvider.notifier)
        .startThreadQa(
          focusedImageKey: _imageFocus?.key,
          focusedImageRef: _imageFocus?.ref,
          threadId: widget.selection.threadId,
          question: question,
          threadTitle: widget.selection.initialTitle,
          boardId: _boardId,
          turnIndex: turnIdx,
          focusedPostId: focusId,
          focusedFloor: focusFloor,
          history: List<ThreadQaTurn>.of(_qaTurns),
          effort: effectiveEffort,
          providerBuilder: widget.providerBuilder,
        );
    _handleStartResult(res);
    if (res.accepted) {
      _imageFocus = null;
      _qaController.clear();
      _pinActiveTurnToTop();
    }
  }

  void _submitBridgeQuestion() {
    final text = _bridgeController.text.trim();
    if (text.isEmpty) return;
    _bridgeController.clear();
    setState(() {
      _activeTab = AiStudioTab.qa;
      _lockedCitation = null;
    });
    unawaited(_askQuestion(text));
  }

  Future<void> _clearQa() async {
    final id = widget.selection.threadId,
        site = ref.read(forumRepositoryProvider).siteId;
    final ok = await showEditorialAdaptiveSheet<bool>(
      context: context,
      builder: (ctx, isDialog) {
        final tokens = DejavuThemeTokens.of(ctx);
        final type = DejavuTypography.of(ctx);
        return EditorialSheetContainer(
          title: '清空本帖追问历史？',
          subtitle: '开启全新对话，不影响已生成的单帖脉络总结',
          isDialog: isDialog,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '本地缓存的多轮追问与动态推荐问题将被清除，你可以随时围绕本帖重新提问。',
                style: type.quoteBody.copyWith(color: tokens.inkSecondary),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: <Widget>[
                  EditorialButton(
                    label: '保留历史',
                    variant: EditorialButtonVariant.subtle,
                    onPressed: () => Navigator.pop(ctx, false),
                  ),
                  EditorialButton(
                    label: '确认新对话',
                    icon: FLucideIcons.rotateCcw,
                    variant: EditorialButtonVariant.ai,
                    onPressed: () => Navigator.pop(ctx, true),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
    if (ok != true || !mounted || id != widget.selection.threadId) return;
    await ref.read(threadQaStoreProvider).clear(site, id);
    unawaited(HapticFeedback.lightImpact());
    if (mounted && id == widget.selection.threadId) {
      setState(() {
        _dismissedQaLimit = true;
        _lockedCitation = null;
        _applySession(null);
      });
    }
  }

  String? _resolvePostId(
    int seq, {
    required bool fromQa,
    Map<int, String>? summaryPostIdsBySeq,
  }) {
    final summaryMap =
        summaryPostIdsBySeq ??
        _cached?.postIdsBySequence ??
        const <int, String>{};
    final map = fromQa
        ? (_qaPostIdsBySeq.isNotEmpty ? _qaPostIdsBySeq : summaryMap)
        : (summaryMap.isNotEmpty ? summaryMap : _qaPostIdsBySeq);
    return map[seq];
  }

  void _handleCitationTap(
    int seq, {
    required bool fromQa,
    Map<int, String>? summaryPostIdsBySeq,
  }) {
    final postId = _resolvePostId(
      seq,
      fromQa: fromQa,
      summaryPostIdsBySeq: summaryPostIdsBySeq,
    );
    if (postId == null || postId.isEmpty) return;
    widget.onLocatePost(postId);
  }

  ReaderHistoryEntry? get _citationOrigin =>
      DejavuLayoutProfile.of(context).usesMasterDetail
      ? ReaderHistoryEntry(
          selection: widget.selection,
          title:
              widget.selection.initialTitle ?? '#${widget.selection.threadId}',
        )
      : null;

  void _askSourceImage(AiCitationSource source) {
    final image = imageTargetFromCitation(source);
    final open = ref.read(forumLinkNavigationHandleProvider).openThread;
    if (open == null) return;
    ref
        .read(aiStudioLaunchIntentProvider.notifier)
        .set(AiStudioLaunchIntent.forImage(image));
    final origin = _citationOrigin;
    if (origin == null) widget.onClose?.call();
    open(
      ThreadSelection(
        threadId: image.threadId,
        locator: ContainingPost(image.postId),
        openAiOnEnter: true,
        spotlightOnEnter: true,
        spotlightIsAi: true,
      ),
      pushOrigin: origin,
    );
  }

  void _peekThread(String tid, int? floor, {String? postId}) {
    unawaited(
      openResolvedForumLink(
        context,
        ref,
        ThreadLinkTarget(
          threadId: tid,
          postId: postId,
          canonicalUri: ref
              .read(forumAdapterProvider)
              .threadWebUri(tid, postId: postId),
        ),
        currentThreadId: widget.selection.threadId,
        targetFloor: floor,
        pushOrigin: _citationOrigin,
        sourceLabel: 'AI 工作室引用',
      ),
    );
  }

  void _lockCitation(
    EditorialCitationData citation,
    List<AiCitationSource> sources,
  ) {
    // T numbers are local to a single turn. Resolve against the tapped answer.
    if (citation.voice == EditorialCitationVoice.thread) {
      final parts = citation.key.split('#');
      final tid = sources
          .where((s) => s.kind == AiCitationKind.thread && s.key == parts.first)
          .firstOrNull
          ?.threadId;
      if (tid != null && tid.isNotEmpty) {
        final floor = parts.length == 2 ? int.tryParse(parts.last) : null;
        citation = _StudioThreadCitation(
          citation,
          tid,
          floor,
          () => _peekThread(tid, floor),
        );
      }
    }
    unawaited(HapticFeedback.selectionClick());
    if (citation.imageKey == null &&
        citation.voice == EditorialCitationVoice.floor &&
        DejavuLayoutProfile.of(context).isPhoneLandscape) {
      // Phone landscape true dual-pane reference mode: jump left prose
      // directly while keeping the right AI drawer open.
      citation.onPrimaryAction?.call();
      return;
    }
    setState(() {
      final locked = _lockedCitation;
      if (locked?.key == citation.key &&
          locked?.imageKey == citation.imageKey &&
          locked?.voice == citation.voice &&
          (citation is! _StudioThreadCitation ||
              (locked is _StudioThreadCitation &&
                  locked.tid == citation.tid))) {
        _lockedCitation = null;
      } else {
        _lockedCitation = citation;
      }
    });
  }

  Map<String, EditorialCitationData> _buildCitationsMap({
    required bool fromQa,
    Map<int, String>? summaryPostIdsBySeq,
    List<AiCitationSource> extraCitations = const <AiCitationSource>[],
  }) {
    final map = <String, EditorialCitationData>{};
    final summaryMap =
        summaryPostIdsBySeq ??
        _cached?.postIdsBySequence ??
        const <int, String>{};
    final seqMap = fromQa
        ? (_qaPostIdsBySeq.isNotEmpty ? _qaPostIdsBySeq : summaryMap)
        : (summaryMap.isNotEmpty ? summaryMap : _qaPostIdsBySeq);
    for (final entry in seqMap.entries) {
      final seq = entry.key;
      final postId = entry.value;
      final post = _postIndexById[postId];
      final floorNum = post?.floor ?? seq;
      final author = post?.authorName.trim() ?? '';
      final plain = post == null
          ? ''
          : post.content.plainText().replaceAll(RegExp(r'\s+'), ' ').trim();
      final excerpt = plain.length > 220
          ? '${plain.substring(0, 219)}…'
          : plain;
      map['$seq'] = EditorialCitationData(
        key: '$seq',
        voice: EditorialCitationVoice.floor,
        code: '#$floorNum',
        contextLabel: author,
        title: author.isEmpty ? '#$floorNum 楼' : '#$floorNum · $author',
        excerpt: excerpt,
        meta: post == null
            ? ''
            : '${post.postedAt.toLocal().month}/${post.postedAt.toLocal().day} ${post.postedAt.toLocal().hour.toString().padLeft(2, '0')}:${post.postedAt.toLocal().minute.toString().padLeft(2, '0')}',
        primaryActionLabel: '定位原楼 →',
        secondaryActionLabel: '追问此楼',
        onPrimaryAction: () => _handleCitationTap(
          seq,
          fromQa: fromQa,
          summaryPostIdsBySeq: summaryPostIdsBySeq,
        ),
        onSecondaryAction: () => setState(() {
          _lockedCitation = null;
          _activeTab = AiStudioTab.qa;
          _imageFocus = null;
          _focusedPostId = postId;
          _focusedFloor = floorNum;
        }),
      );
    }

    for (final src in extraCitations) {
      if (src.key.isEmpty) continue;
      if (src.imageKey != null) {
        final tid = src.threadId;
        if (tid != null && tid.isNotEmpty && tid != widget.selection.threadId) {
          // A foreign image must never claim a local 图n·#m alias or send
          // a foreign PID to the current reader / QA context.
          map[src.key] = imageEvidenceData(
            src,
            locate: () => _peekThread(tid, src.floor, postId: src.postId),
            ask: () => _askSourceImage(src),
          );
          continue;
        }
        final data = imageEvidenceData(
          src,
          locate: () => widget.onLocatePost(src.postId!),
          ask: () {
            setState(() {
              _imageFocus = imageTargetFromCitation(src);
              _lockedCitation = null;
              _focusedPostId = src.postId;
              _focusedFloor = src.floor;
              _activeTab = AiStudioTab.qa;
            });
            _qaInputFocusNode.requestFocus();
          },
        );
        map[src.key] = data;
        map[src.label] = data;
        for (final entry in seqMap.entries.where(
          (e) => e.value == src.postId,
        )) {
          map.putIfAbsent('图${src.imageIndex}·#${entry.key}', () => data);
        }
      } else if (src.kind == AiCitationKind.web) {
        final url = src.url ?? '';
        final forumTarget = resolveActiveForumLink(ref, url);
        map[src.key] = EditorialCitationData(
          key: src.key,
          voice: forumTarget != null
              ? EditorialCitationVoice.thread
              : EditorialCitationVoice.web,
          code: forumTarget != null ? '¶' : '↗',
          contextLabel: src.label.isNotEmpty
              ? src.label
              : extractWebDomain(url),
          title: src.title.isNotEmpty ? src.title : url,
          excerpt: src.excerpt,
          meta: url,
          primaryActionLabel: forumTarget != null ? '应用内速览' : '浏览器打开 ↗',
          onPrimaryAction: url.isEmpty
              ? null
              : () => unawaited(
                  forumTarget != null
                      ? openResolvedForumLink(
                          context,
                          ref,
                          forumTarget,
                          mode: ForumLinkOpenMode.peek,
                          currentThreadId: widget.selection.threadId,
                          pushOrigin: _citationOrigin,
                          sourceLabel: 'AI 工作室引用',
                        )
                      : launchExternalCitationUrl(url),
                ),
        );
      } else if (src.kind == AiCitationKind.thread) {
        map[src.key] = EditorialCitationData(
          key: src.key,
          voice: EditorialCitationVoice.thread,
          code: '¶ ${src.key}',
          contextLabel: src.label.isNotEmpty ? src.label : src.title,
          title: src.title,
          excerpt: src.excerpt,
          meta: src.meta,
          primaryActionLabel: '查看原帖',
        );
      }
    }
    return map;
  }

  void _consumeLaunchIntentIfMatching(AiStudioLaunchIntent? intent) {
    if (intent == null || intent.threadId != widget.selection.threadId) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ref.read(aiStudioLaunchIntentProvider) != intent) return;
      ref.read(aiStudioLaunchIntentProvider.notifier).set(null);
      final nextMode = intent.summaryMode;
      setState(() {
        _activeTab = intent.startInQa ? AiStudioTab.qa : AiStudioTab.summary;
        _lockedCitation = null;
        if (nextMode != null) {
          _mode = nextMode;
          _modeChosenByUser = true;
          _currentHash = null;
          _copiedSummary = false;
        }
        if (intent.focusedPostId != null) {
          _imageFocus = intent.focusedImage;
          _focusedPostId = intent.focusedPostId;
          _focusedFloor = intent.focusedFloor;
        }
        if (intent.prefilledQuestion != null &&
            intent.prefilledQuestion!.isNotEmpty) {
          _qaController.text = intent.prefilledQuestion!;
          _qaHasText = _qaController.text.trim().isNotEmpty;
        }
      });
      if (nextMode != null) {
        _rememberLens(nextMode);
        unawaited(_inspectPrompt());
        _scrollActiveLensIntoView();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final settings = ref.watch(appSettingsProvider);
    final orchestratorState = ref.watch(aiTaskOrchestratorProvider);
    final orchestrator = ref.read(aiTaskOrchestratorProvider.notifier);

    final threadSummaryTasks = orchestratorState.summaryTasksForThread(
      widget.selection.threadId,
    );
    final summaryTask = _summaryTaskForMode(orchestratorState, _mode);
    final anySummaryGenerating = threadSummaryTasks.any((t) => t.isRunning);
    final runningSummaryModes = <SummaryMode>{
      for (final t in threadSummaryTasks)
        if (t.isRunning && t.targetRoute.summaryMode != null)
          t.targetRoute.summaryMode!,
    };
    final qaTask = _qaTaskOf(orchestratorState);
    final followupsTask = _followupsTaskOf(orchestratorState);
    final taskSummary =
        (summaryTask != null &&
            summaryTask.isCompleted &&
            summaryTask.resultSummary?.mode == _mode)
        ? summaryTask.resultSummary
        : null;
    final effectiveCached = _cached ?? taskSummary;
    final generating = summaryTask?.isRunning ?? false;
    final qaRunning = qaTask?.isRunning ?? false;
    final followupsRunning = followupsTask?.isRunning ?? false;
    final qaGenerating = qaRunning || followupsRunning;
    final qaRefreshingFollowups = followupsRunning && !qaRunning;

    _syncQaBufferListener(
      qaRunning ? orchestrator.streamBufferFor(_qaTaskId) : null,
    );

    // React to orchestrator completions & failures for this thread (across all lenses).
    ref.listen<AiOrchestratorState>(aiTaskOrchestratorProvider, (prev, next) {
      final nextSums = next.summaryTasksForThread(widget.selection.threadId);
      final completedSums = <AiManagedTask>[];
      for (final nextSum in nextSums) {
        final prevSum = prev?.taskById(nextSum.id);
        if (nextSum.isCompleted &&
            nextSum.resultSummary != null &&
            (nextSum.updatedAtMs != prevSum?.updatedAtMs ||
                prevSum?.status != AiTaskStatus.completed)) {
          completedSums.add(nextSum);
        }
      }
      if (completedSums.isNotEmpty) {
        unawaited(HapticFeedback.lightImpact());
        if (mounted) {
          setState(() {
            for (final nextSum in completedSums) {
              final saved = nextSum.resultSummary!;
              _cachedByMode[saved.mode] = saved;
              if (saved.mode == _mode) {
                _currentHash = saved.promptHash;
              }
              if (nextSum.resultUsage != null) {
                _lastUsageByMode[saved.mode] = nextSum.resultUsage!;
              }
              _lastGeneratedSummaryEffortByMode[saved.mode] = nextSum.effort;
              if (nextSum.resultPostsById.isNotEmpty) {
                _postIndexById = nextSum.resultPostsById;
                _loadedPostsCount = nextSum.resultPostsById.length;
                var maxKey = _highestKnownSortKey;
                for (final p in nextSum.resultPostsById.values) {
                  if (p.sortKey > maxKey) maxKey = p.sortKey;
                }
                _highestKnownSortKey = maxKey;
              }
              _dismissedSummaryLimitModes.remove(saved.mode);
            }
          });
          unawaited(_inspectNewFloors());
        }
      }
      final prevQa = prev?.taskById(_qaTaskId);
      final nextQa = next.taskById(_qaTaskId);
      if (nextQa != null &&
          (nextQa.updatedAtMs != prevQa?.updatedAtMs ||
              nextQa.status != prevQa?.status)) {
        if (nextQa.isCompleted && nextQa.resultSession != null) {
          unawaited(HapticFeedback.lightImpact());
          if (mounted) {
            setState(() {
              _qaPinnedToActiveTurn = false;
              _qaPostIdsBySeq = nextQa.resultPostIdsBySequence;
              if (nextQa.resultPostsById.isNotEmpty) {
                _postIndexById = nextQa.resultPostsById;
              }
              _imageFocus = null;
              _focusedPostId = null;
              _focusedFloor = null;
              _applySession(nextQa.resultSession);
            });
          }
        } else if (nextQa.isFailed && nextQa.outputLimitError != null) {
          if (mounted && nextQa.activeQuestion.isNotEmpty) {
            setState(() {
              _qaPinnedToActiveTurn = false;
              _dismissedQaLimit = false;
              _qaController.value = TextEditingValue(
                text: nextQa.activeQuestion,
                selection: TextSelection.collapsed(
                  offset: nextQa.activeQuestion.length,
                ),
              );
            });
          }
        } else if (nextQa.status.isTerminal && mounted) {
          setState(() => _qaPinnedToActiveTurn = false);
        }
      }

      final prevFol = prev?.taskById(_followupsTaskId);
      final nextFol = next.taskById(_followupsTaskId);
      if (nextFol != null &&
          nextFol.isCompleted &&
          nextFol.resultSession != null &&
          (nextFol.updatedAtMs != prevFol?.updatedAtMs ||
              prevFol?.status != AiTaskStatus.completed)) {
        if (mounted) {
          setState(() => _applySession(nextFol.resultSession));
        }
      }
    });

    final localViewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;
    final view = View.maybeOf(context);
    final rootViewInsetsBottom = view == null
        ? 0.0
        : view.viewInsets.bottom / view.devicePixelRatio;
    // Also subscribe to MediaQueryData.size / viewInsets via WidgetsBinding
    // metric changes when Scaffold consumes viewInsets above us.
    final keyboardBottom = localViewInsetsBottom > rootViewInsetsBottom
        ? localViewInsetsBottom
        : rootViewInsetsBottom;
    final keyboardOpen = keyboardBottom > 0;

    if (keyboardBottom > _lastKeyboardBottom &&
        _activeTab == AiStudioTab.qa &&
        !_qaUserDetached) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _qaUserDetached) return;
        if (qaGenerating && _qaPinnedToActiveTurn) {
          _pinActiveTurnToTop();
        } else if (_qaTurns.isNotEmpty) {
          _scrollQaToBottom(animated: false);
        }
      });
    }
    _lastKeyboardBottom = keyboardBottom;

    ref.listen(boardIntelligenceProvider, (previous, next) {
      if (!next.lenses(_boardId).contains(_mode)) {
        _cancelGeneration(mode: _mode);
        final fallback = next.defaultLens(_boardId);
        setState(() {
          _mode = fallback;
          _currentHash = null;
        });
        _rememberLens(fallback);
        unawaited(_inspectPrompt());
        _scrollActiveLensIntoView(animated: false);
      }
    });
    ref.listen(externalAiHandoffProvider.select((s) => s.archiveRevision), (
      previous,
      next,
    ) {
      if (previous != next && mounted) {
        final archived = ref.read(externalAiHandoffProvider).autoArchived;
        if (archived != null &&
            archived.threadId == widget.selection.threadId) {
          if (archived.kind == ExternalHandoffKind.singleFloor) {
            _imageFocus = null;
            _focusedPostId = null;
            _focusedFloor = null;
          } else if (archived.kind == ExternalHandoffKind.threadSummary &&
              archived.summaryMode != null) {
            _mode = archived.summaryMode!;
            _modeChosenByUser = true;
            _rememberLens(archived.summaryMode!);
          }
        }
        unawaited(_loadCachedAndInspectPosts());
      }
    });
    final launchIntent = ref.watch(aiStudioLaunchIntentProvider);
    _consumeLaunchIntentIfMatching(launchIntent);
    final handoffState = ref.watch(externalAiHandoffProvider);
    final autoArchivedForThread =
        handoffState.autoArchived?.threadId == widget.selection.threadId
        ? handoffState.autoArchived
        : null;
    final pendingReplaceForThread =
        handoffState.pendingReplace?.handoff.threadId ==
            widget.selection.threadId
        ? handoffState.pendingReplace
        : null;

    final summaryTaskMatchesMode =
        summaryTask?.targetRoute.summaryMode == null ||
        summaryTask?.targetRoute.summaryMode == _mode;
    final summaryLimit =
        (!_dismissedSummaryLimitModes.contains(_mode) &&
            summaryTask != null &&
            summaryTask.isFailed &&
            summaryTaskMatchesMode)
        ? summaryTask.outputLimitError
        : null;
    final qaLimit = (!_dismissedQaLimit)
        ? ((followupsTask?.isFailed == true &&
                  followupsTask?.outputLimitError != null)
              ? followupsTask!.outputLimitError
              : (qaTask?.isFailed == true ? qaTask!.outputLimitError : null))
        : null;
    final followupLimit =
        !_dismissedQaLimit &&
        followupsTask?.isFailed == true &&
        followupsTask?.outputLimitError != null;
    final activeTaskForError = _activeTab == AiStudioTab.summary
        ? (summaryTaskMatchesMode ? summaryTask : null)
        : (qaTask ?? followupsTask);
    final budgetExceeded = activeTaskForError?.budgetExceeded ?? false;
    final errorMessage =
        _localErrorMessage ??
        (activeTaskForError != null &&
                activeTaskForError.isFailed &&
                activeTaskForError.outputLimitError == null
            ? (activeTaskForError.error is LlmException
                  ? (activeTaskForError.error! as LlmException).message
                  : activeTaskForError.errorText.isNotEmpty
                  ? activeTaskForError.errorText
                  : (_activeTab == AiStudioTab.summary
                        ? '生成摘要失败，请检查网络或模型配置'
                        : '追问失败，请检查网络或模型配置'))
            : null);

    final newFloorDelta =
        (effectiveCached != null &&
            _highestKnownSortKey > effectiveCached.coveredUntilSortKey)
        ? (_loadedPostsCount - effectiveCached.coveredPostCount).clamp(1, 9999)
        : 0;
    final lensDiffersFromCache =
        effectiveCached != null && effectiveCached.mode != _mode;

    final activeRunningSummaryTask = generating
        ? summaryTask
        : (anySummaryGenerating
              ? threadSummaryTasks.firstWhere((t) => t.isRunning)
              : null);
    final summaryHairlinePhase = activeRunningSummaryTask != null
        ? mapAiRunPhase(
            activeRunningSummaryTask.ledger?.phase ?? AiRunPhase.tooling,
          )
        : EditorialAiProgressPhase.idle;
    final qaHairlinePhase = qaGenerating
        ? mapAiRunPhase(
            (qaRunning
                    ? qaTask?.ledger?.phase
                    : followupsTask?.ledger?.phase) ??
                AiRunPhase.tooling,
          )
        : EditorialAiProgressPhase.idle;
    final activeHairlinePhase = _activeTab == AiStudioTab.summary
        ? summaryHairlinePhase
        : qaHairlinePhase;

    return ColoredBox(
      color: tokens.bgSurface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Compact single-row editorial header (~46px) with zero-layout-space
          // overlaid Optical-B hairline on the 1px borderSubtle bottom edge.
          _buildCompactHeader(
            tokens: tokens,
            type: type,
            settings: settings,
            cachedSummary: effectiveCached,
            generating: generating,
            qaGenerating: qaGenerating,
            summaryLimit: summaryLimit,
            newFloorDelta: newFloorDelta,
            lensDiffersFromCache: lensDiffersFromCache,
            hairlinePhase: activeHairlinePhase,
          ),

          // Summary underline lens bar (lightweight, borderless pills replaced)
          if (_activeTab == AiStudioTab.summary)
            _buildSummaryLensBar(
              tokens,
              type,
              settings,
              cachedSummary: effectiveCached,
              generating: generating,
              runningModes: runningSummaryModes,
              summaryLimit: summaryLimit,
            ),

          if (_concurrencyNotice != null)
            AiConcurrencyLimitBanner(
              message: _concurrencyNotice!,
              onDismiss: () => setState(() => _concurrencyNotice = null),
              onManageQueue: () => ref
                  .read(aiTaskNavigationHandleProvider)
                  .openQueueSheet
                  ?.call(),
            ),

          if (_activeTab == AiStudioTab.summary &&
              summaryTask != null &&
              summaryTask.isInterrupted)
            EditorialStatusBanner(
              key: const Key('thread_summary_interrupted_banner'),
              tone: EditorialBannerTone.danger,
              message: summaryTask.currentStepHeadline,
              actionLabel: '一键重跑',
              wrapActionOnNarrow: true,
              onAction: () => unawaited(() async {
                final res = await orchestrator.replayInterruptedTask(
                  summaryTask.id,
                  providerBuilder: widget.providerBuilder,
                );
                if (mounted) _handleStartResult(res);
              }()),
            ),

          // C1-C external AI reply return banners (auto-archived + undo, or
          // strict preserve-old confirmation when an existing summary exists)
          if (_activeTab == AiStudioTab.summary &&
              pendingReplaceForThread != null)
            ExternalReplyReplaceBanner(
              pendingReplace: pendingReplaceForThread,
              onReplace: () => unawaited(
                ref
                    .read(externalAiHandoffProvider.notifier)
                    .confirmReplaceSummary(),
              ),
              onDismiss: () => ref
                  .read(externalAiHandoffProvider.notifier)
                  .dismissPendingReplace(),
            )
          else if (autoArchivedForThread != null &&
              ((_activeTab == AiStudioTab.summary &&
                      autoArchivedForThread.kind ==
                          ExternalHandoffKind.threadSummary) ||
                  (_activeTab == AiStudioTab.qa &&
                      autoArchivedForThread.kind ==
                          ExternalHandoffKind.singleFloor)))
            EditorialStatusBanner(
              key: const Key('external_reply_auto_archived_banner'),
              tone: EditorialBannerTone.ai,
              message: autoArchivedForThread.bannerMessage,
              wrapActionOnNarrow: true,
              actionLabel: '撤销',
              onAction: () => unawaited(
                ref.read(externalAiHandoffProvider.notifier).undoAutoArchived(),
              ),
            )
          else if (_handoffNotice != null)
            EditorialStatusBanner(
              key: const Key('external_handoff_notice_banner'),
              tone: EditorialBannerTone.ai,
              message: _handoffNotice!,
            ),

          if (_activeTab == AiStudioTab.qa && qaLimit != null)
            EditorialStatusBanner(
              tone: EditorialBannerTone.warn,
              message: qaLimit.message,
              wrapActionOnNarrow: true,
              actionLabel: followupLimit ? '再换一批' : '调整输出上限',
              onAction: followupLimit
                  ? () => _askQuestion('换一批', refresh: true)
                  : () => AiEngineSettingsPage.openAtOutputLimit(context),
            )
          else if (budgetExceeded && errorMessage != null)
            EditorialStatusBanner(
              tone: EditorialBannerTone.warn,
              message: errorMessage,
              actionLabel: '调整预算',
              onAction: widget.onOpenSettings,
            )
          else if (errorMessage != null)
            EditorialStatusBanner(
              tone: EditorialBannerTone.danger,
              message: errorMessage,
              actionLabel: settings.isLlmConfigured ? '重试' : '去配置',
              onAction: settings.isLlmConfigured
                  ? () {
                      if (_activeTab == AiStudioTab.summary) {
                        unawaited(_generate(forceRegenerate: false));
                      } else {
                        setState(() => _localErrorMessage = null);
                        if (qaTask != null) {
                          orchestrator.clearTaskError(qaTask.id);
                        }
                      }
                    }
                  : widget.onOpenSettings,
            ),

          // Body: Summary Canvas OR Grounded Q&A Conversation
          Expanded(
            child: _activeTab == AiStudioTab.summary
                ? _buildSummaryBody(
                    tokens,
                    type,
                    settings,
                    cachedSummary: effectiveCached,
                    summaryTask: summaryTask,
                    generating: generating,
                    summaryLimit: summaryLimit,
                    newFloorDelta: newFloorDelta,
                    lensDiffersFromCache: lensDiffersFromCache,
                  )
                : _buildQaBody(
                    tokens,
                    type,
                    settings,
                    qaTask: qaTask,
                    followupsTask: followupsTask,
                    qaGenerating: qaGenerating,
                    qaRefreshingFollowups: qaRefreshingFollowups,
                    keyboardOpen: keyboardOpen,
                  ),
          ),

          // Docked Click-to-Lock Citation Bar (above composer / summary bridge)
          if (_lockedCitation != null)
            _DockedCitationBar(
              citation: _lockedCitation!,
              onClose: () => setState(() => _lockedCitation = null),
            ),

          // Footer: Summary Bridge α OR Docked Two-Row Auto-Grow Q&A Composer
          if (_activeTab == AiStudioTab.summary)
            _buildSummaryBridgeFooter(
              tokens,
              type,
              settings,
              generating: generating,
            )
          else
            _buildQaComposerFooter(
              tokens,
              type,
              settings,
              qaGenerating: qaGenerating,
              keyboardOpen: keyboardOpen,
            ),
        ],
      ),
    );
  }

  Widget _buildCompactHeader({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required AppSettings settings,
    required StoredSummary? cachedSummary,
    required bool generating,
    required bool qaGenerating,
    required LlmOutputLimitException? summaryLimit,
    required int newFloorDelta,
    required bool lensDiffersFromCache,
    required EditorialAiProgressPhase hairlinePhase,
  }) {
    final hasInAppLlm =
        settings.isLlmConfigured || widget.providerBuilder != null;
    final showSummaryRefresh =
        _activeTab == AiStudioTab.summary &&
        summaryLimit == null &&
        !generating &&
        cachedSummary != null;
    final shortViewport = DejavuLayoutProfile.of(context).isShortViewport;
    return Stack(
      children: <Widget>[
        Container(
          constraints: BoxConstraints(minHeight: shortViewport ? 36 : 46),
          padding: shortViewport
              ? const EdgeInsets.fromLTRB(10, 3, 4, 3)
              : const EdgeInsets.fromLTRB(12, 6, 6, 6),
          decoration: BoxDecoration(
            color: tokens.bgSurface,
            border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final refreshLabel = lensDiffersFromCache
                  ? '按此视角重析'
                  : newFloorDelta > 0
                  ? '+$newFloorDelta 新楼更新'
                  : '重新生成';
              final refreshVariant = (lensDiffersFromCache || newFloorDelta > 0)
                  ? EditorialButtonVariant.ai
                  : EditorialButtonVariant.subtle;
              final isNarrowHeader = constraints.maxWidth < 460;
              final refreshControl = showSummaryRefresh
                  ? (hasInAppLlm
                        ? AiEffortSplitActionButton(
                            selected: _effectiveSummaryEffort(settings),
                            isLocalOverride: _summaryEffortOverride != null,
                            effortKey: const Key(
                              'ai_summary_header_effort_selector',
                            ),
                            actionKey: const Key('ai_summary_refresh'),
                            label: refreshLabel,
                            icon: FLucideIcons.refreshCw,
                            compact: true,
                            variant: refreshVariant,
                            effortEnabled: !generating,
                            actionEnabled: !generating,
                            onEffortChanged: (effort) => setState(
                              () => _summaryEffortOverride =
                                  effort == settings.llmReasoningEffort
                                  ? null
                                  : effort,
                            ),
                            onPressed: () {
                              unawaited(
                                _generate(
                                  forceRegenerate:
                                      lensDiffersFromCache ||
                                      newFloorDelta == 0,
                                ),
                              );
                            },
                          )
                        : EditorialButton(
                            key: const Key('ai_summary_refresh'),
                            label: refreshLabel,
                            icon: FLucideIcons.refreshCw,
                            compact: true,
                            variant: refreshVariant,
                            onPressed: () {
                              unawaited(
                                _sendToExternalAi(
                                  kind: ExternalHandoffKind.threadSummary,
                                ),
                              );
                            },
                          ))
                  : null;
              final closeBtn = widget.onClose != null
                  ? IconButton(
                      tooltip: '收起 AI 侧栏 (S / Esc)',
                      onPressed: widget.onClose,
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        FLucideIcons.x,
                        size: 16,
                        color: tokens.inkSecondary,
                      ),
                    )
                  : null;

              final tight =
                  constraints.maxWidth <
                  MediaQuery.textScalerOf(context).scale(250);
              final switcher = _CompactModeSwitcher(
                tight: tight,
                activeTab: _activeTab,
                qaTurnCount: _qaTurns.length,
                onChanged: (next) {
                  if (next == _activeTab) return;
                  unawaited(HapticFeedback.selectionClick());
                  setState(() {
                    _activeTab = next;
                    _lockedCitation = null;
                  });
                },
              );

              if (isNarrowHeader) {
                // Strict single-row header on narrow mobile widths: mode switcher
                // pinned left, close button pinned right. The summary refresh split
                // control moves into the scrollable summary body so the top chrome
                // stays a crisp 46px single line.
                return Row(
                  children: <Widget>[
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: switcher,
                        ),
                      ),
                    ),
                    if (_activeTab == AiStudioTab.qa &&
                        _qaTurns.isNotEmpty &&
                        !qaGenerating)
                      if (tight)
                        IconButton(
                          key: const Key('ai_qa_new_chat'),
                          tooltip: '新对话',
                          onPressed: _clearQa,
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          padding: EdgeInsets.zero,
                          icon: Icon(
                            FLucideIcons.rotateCcw,
                            size: 14,
                            color: tokens.inkSecondary,
                          ),
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.only(right: 2),
                          child: EditorialButton(
                            key: const Key('ai_qa_new_chat'),
                            label: '新对话',
                            icon: FLucideIcons.rotateCcw,
                            compact: true,
                            variant: EditorialButtonVariant.ghost,
                            onPressed: _clearQa,
                          ),
                        ),
                    if (_activeTab == AiStudioTab.qa &&
                        ref.watch(debugVisibleProvider))
                      Tooltip(
                        message: '查看本次 AI 调试链路',
                        child: InkWell(
                          key: const Key('thread_qa_debug_trace_btn'),
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rXs,
                          ),
                          onTap: () => unawaited(
                            showAiRunTraceInspectorSheet(
                              context,
                              debugHub: ref
                                  .read(appDependenciesProvider)
                                  .debugHub,
                              featureFilter: 'threadQa',
                              titleContains: widget.selection.threadId,
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: Icon(
                              FLucideIcons.activity,
                              size: 14,
                              color: tokens.accentAi,
                            ),
                          ),
                        ),
                      ),
                    ?closeBtn,
                  ],
                );
              }

              final trailingActions = Wrap(
                spacing: 4,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  ?refreshControl,
                  if (_activeTab == AiStudioTab.qa &&
                      _qaTurns.isNotEmpty &&
                      !qaGenerating)
                    Padding(
                      padding: const EdgeInsets.only(right: 2),
                      child: EditorialButton(
                        key: const Key('ai_qa_new_chat'),
                        label: '新对话',
                        icon: FLucideIcons.rotateCcw,
                        compact: true,
                        variant: EditorialButtonVariant.ghost,
                        onPressed: _clearQa,
                      ),
                    ),
                  if (_activeTab == AiStudioTab.qa &&
                      ref.watch(debugVisibleProvider))
                    Tooltip(
                      message: '查看本次 AI 调试链路',
                      child: InkWell(
                        key: const Key('thread_qa_debug_trace_btn'),
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rXs,
                        ),
                        onTap: () => unawaited(
                          showAiRunTraceInspectorSheet(
                            context,
                            debugHub: ref
                                .read(appDependenciesProvider)
                                .debugHub,
                            featureFilter: 'threadQa',
                            titleContains: widget.selection.threadId,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Icon(
                            FLucideIcons.activity,
                            size: 14,
                            color: tokens.accentAi,
                          ),
                        ),
                      ),
                    ),
                  ?closeBtn,
                ],
              );

              return _buildHeaderWrap(
                switcher: switcher,
                trailingActions: trailingActions,
              );
            },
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
    );
  }

  Widget _buildSummaryLensBar(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    AppSettings settings, {
    required StoredSummary? cachedSummary,
    required bool generating,
    required Set<SummaryMode> runningModes,
    required LlmOutputLimitException? summaryLimit,
  }) {
    final lenses = ref.watch(boardIntelligenceProvider).lenses(_boardId);
    final metaLabel = cachedSummary != null
        ? '覆盖 ${cachedSummary.coveredPostCount} 楼'
        : (_loadedPostsCount > 0 ? '共 $_loadedPostsCount 楼' : '');

    return Container(
      decoration: BoxDecoration(
        color: tokens.bgCanvas,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Stack(
              children: <Widget>[
                NotificationListener<ScrollMetricsNotification>(
                  onNotification: (_) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) _updateLensScrollFades();
                    });
                    return false;
                  },
                  child: SingleChildScrollView(
                    controller: _lensScrollController,
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: <Widget>[
                        for (final mode in lenses)
                          _UnderlineLensTab(
                            key: _keyForLens(mode),
                            label: _prompts.labelFor(mode),
                            selected: _mode == mode,
                            hasCached: _cachedByMode.containsKey(mode),
                            isRunning: runningModes.contains(mode),
                            onTap: () {
                              if (_mode == mode) return;
                              _modeChosenByUser = true;
                              _rememberLens(mode);
                              setState(() {
                                _mode = mode;
                                _currentHash = null;
                                _localErrorMessage = null;
                                _lockedCitation = null;
                                _copiedSummary = false;
                              });
                              unawaited(_inspectPrompt());
                              _scrollActiveLensIntoView();
                            },
                          ),
                      ],
                    ),
                  ),
                ),
                if (_lensCanScrollLeft)
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: 18,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                            colors: <Color>[
                              tokens.bgCanvas,
                              tokens.bgCanvas.withValues(alpha: 0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                if (_lensCanScrollRight)
                  Positioned(
                    right: 0,
                    top: 0,
                    bottom: 0,
                    width: 22,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.centerRight,
                            end: Alignment.centerLeft,
                            colors: <Color>[
                              tokens.bgCanvas,
                              tokens.bgCanvas.withValues(alpha: 0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (metaLabel.isNotEmpty) ...<Widget>[
            const SizedBox(width: 8),
            Text(
              metaLabel,
              style: type.metaMono.copyWith(
                fontSize: 10.5,
                color: tokens.inkMuted,
              ),
            ),
          ],
          if (ref.watch(debugVisibleProvider)) ...<Widget>[
            const SizedBox(width: 2),
            Tooltip(
              message: '查看本次 AI 调试链路',
              child: InkWell(
                key: const Key('thread_studio_debug_trace_btn'),
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                onTap: () => unawaited(
                  showAiRunTraceInspectorSheet(
                    context,
                    debugHub: ref.read(appDependenciesProvider).debugHub,
                    featureFilter: _activeTab == AiStudioTab.summary
                        ? 'threadSummary'
                        : 'threadQa',
                    titleContains: widget.selection.threadId,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(5),
                  child: Icon(
                    FLucideIcons.activity,
                    size: 13.5,
                    color: tokens.accentAi,
                  ),
                ),
              ),
            ),
          ],
          if (summaryLimit == null &&
              cachedSummary != null &&
              !generating) ...<Widget>[
            const SizedBox(width: 2),
            Tooltip(
              message: _copiedSummary ? '已复制摘要' : '复制摘要 Markdown',
              child: InkWell(
                key: const Key('ai_summary_copy'),
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                onTap: () {
                  unawaited(
                    Clipboard.setData(
                      ClipboardData(text: cachedSummary.summaryMd),
                    ),
                  );
                  unawaited(HapticFeedback.lightImpact());
                  _markCopied(summary: true);
                },
                child: Padding(
                  padding: const EdgeInsets.all(5),
                  child: Icon(
                    _copiedSummary ? FLucideIcons.check : FLucideIcons.copy,
                    size: 13.5,
                    color: _copiedSummary
                        ? tokens.semanticPositive
                        : tokens.inkMuted,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSummaryBody(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    AppSettings settings, {
    required StoredSummary? cachedSummary,
    required AiManagedTask? summaryTask,
    required bool generating,
    required LlmOutputLimitException? summaryLimit,
    required int newFloorDelta,
    required bool lensDiffersFromCache,
  }) {
    final orchestrator = ref.read(aiTaskOrchestratorProvider.notifier);
    final summaryLedger = summaryTask?.ledger;
    if (_loadingCache) {
      return const SingleChildScrollView(
        padding: EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            EditorialPulseSkeleton(width: 140, height: 14),
            SizedBox(height: 12),
            EditorialPulseSkeleton(height: 12),
            SizedBox(height: 8),
            EditorialPulseSkeleton(width: 220, height: 12),
          ],
        ),
      );
    }
    if (generating && summaryTask != null) {
      final streamBuffer = orchestrator.streamBufferFor(summaryTask.id);
      final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      return ListView(
        controller: _summaryScrollController,
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          _buildLedger(
            ledger: summaryLedger,
            fallbackProgress:
                summaryTask.stageProgress ??
                const AiStageProgress(
                  stepIndex: 1,
                  totalSteps: 2,
                  fraction: 0,
                  title: '整理全帖楼层',
                  detail: '读取本地缓存',
                ),
            running: true,
            liveElapsedMs: summaryTask.liveElapsedMs(nowMs),
            onStop: _cancelGeneration,
            onSkipTool: (tool) =>
                orchestrator.requestSkipTool(summaryTask.id, tool),
          ),
          const SizedBox(height: 14),
          if (streamBuffer != null)
            StreamingAiMarkdown(
              key: ValueKey<String>('summary_stream_${summaryTask.id}'),
              buffer: streamBuffer,
              placeholder: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  EditorialPulseSkeleton(width: 120, height: 14),
                  SizedBox(height: 10),
                  EditorialPulseSkeleton(height: 12),
                  SizedBox(height: 8),
                  EditorialPulseSkeleton(width: 240, height: 12),
                ],
              ),
            )
          else if (summaryTask.streamedText.isNotEmpty)
            AiEditorialMarkdownView(
              markdown: summaryTask.streamedText,
              isStreaming: true,
            ),
        ],
      );
    }
    final limit = summaryLimit;
    if (limit != null) {
      return ListView(
        controller: _summaryScrollController,
        padding: const EdgeInsets.all(16),
        children: [
          EditorialStatusBanner(
            tone: EditorialBannerTone.warn,
            message: cachedSummary == null
                ? limit.message
                : '${limit.message}已保留上一版摘要。',
            actionLabel: '调整输出上限',
            wrapActionOnNarrow: true,
            onAction: () => AiEngineSettingsPage.openAtOutputLimit(context),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (settings.isLlmConfigured || widget.providerBuilder != null)
                AiEffortSplitActionButton(
                  selected: _effectiveSummaryEffort(settings),
                  isLocalOverride: _summaryEffortOverride != null,
                  effortKey: const Key('ai_summary_limit_effort_selector'),
                  label: '重新生成',
                  icon: FLucideIcons.refreshCw,
                  compact: true,
                  variant: EditorialButtonVariant.ai,
                  effortEnabled: !generating,
                  actionEnabled: !generating,
                  onEffortChanged: (effort) => setState(
                    () => _summaryEffortOverride =
                        effort == settings.llmReasoningEffort ? null : effort,
                  ),
                  onPressed: () => unawaited(
                    _generate(
                      forceRegenerate: summaryTask?.retryFullSummary ?? false,
                    ),
                  ),
                )
              else
                EditorialButton(
                  label: '重新生成',
                  icon: FLucideIcons.refreshCw,
                  compact: true,
                  variant: EditorialButtonVariant.ai,
                  onPressed: () => unawaited(
                    _generate(
                      forceRegenerate: summaryTask?.retryFullSummary ?? false,
                    ),
                  ),
                ),
              if (cachedSummary != null)
                EditorialButton(
                  label: '查看已保存摘要',
                  compact: true,
                  variant: EditorialButtonVariant.subtle,
                  onPressed: () =>
                      setState(() => _dismissedSummaryLimitModes.add(_mode)),
                ),
            ],
          ),
          if (limit.partialSummary.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text(
              '本次未完成的摘要',
              style: type.microCaps.copyWith(color: tokens.accentAi),
            ),
            const SizedBox(height: 8),
            AiEditorialMarkdownView(
              markdown: limit.partialSummary,
              enableHoverPopover: false,
            ),
          ],
        ],
      );
    }
    if (cachedSummary != null) {
      final modeUsage = _lastUsageByMode[cachedSummary.mode];
      final tokenInfo = modeUsage != null && modeUsage.totalTokens > 0
          ? ' · ${modeUsage.totalTokens} tok'
          : '';
      final effectiveEffortForMeta =
          _lastGeneratedSummaryEffortByMode[cachedSummary.mode] ??
          (summaryTask?.isCompleted == true &&
                  summaryTask?.resultSummary?.mode == cachedSummary.mode
              ? summaryTask!.effort
              : null);
      final effortTag = effectiveEffortForMeta?.explicitReceiptTag;
      final effortMeta =
          effortTag != null && !cachedSummary.auditSummary.contains('思考：')
          ? ' · $effortTag'
          : '';
      final summaryFollowups = (cachedSummary.suggestedFollowups.isNotEmpty)
          ? cachedSummary.suggestedFollowups
          : ThreadQaService.suggestedQuestions(
              contributed: ref
                  .watch(boardIntelligenceProvider)
                  .starterQuestions(_boardId),
            );
      final hasInAppLlm =
          settings.isLlmConfigured || widget.providerBuilder != null;
      final refreshLabel = lensDiffersFromCache
          ? '按此视角重析'
          : newFloorDelta > 0
          ? '+$newFloorDelta 新楼更新'
          : '重新生成';
      final refreshVariant = (lensDiffersFromCache || newFloorDelta > 0)
          ? EditorialButtonVariant.ai
          : EditorialButtonVariant.subtle;
      return LayoutBuilder(
        builder: (context, bodyConstraints) {
          final shortViewport = DejavuLayoutProfile.of(context).isShortViewport;
          final showBodyRefresh = bodyConstraints.maxWidth < 460;
          return ListView(
            controller: _summaryScrollController,
            padding: shortViewport
                ? const EdgeInsets.fromLTRB(12, 8, 12, 12)
                : const EdgeInsets.fromLTRB(16, 12, 16, 20),
            children: <Widget>[
              if (showBodyRefresh)
                Padding(
                  padding: EdgeInsets.only(bottom: shortViewport ? 6 : 10),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      if (hasInAppLlm)
                        AiEffortSplitActionButton(
                          selected: _effectiveSummaryEffort(settings),
                          isLocalOverride: _summaryEffortOverride != null,
                          effortKey: const Key(
                            'ai_summary_header_effort_selector',
                          ),
                          actionKey: const Key('ai_summary_refresh'),
                          label: refreshLabel,
                          icon: FLucideIcons.refreshCw,
                          compact: true,
                          variant: refreshVariant,
                          effortEnabled: !generating,
                          actionEnabled: !generating,
                          onEffortChanged: (effort) => setState(
                            () => _summaryEffortOverride =
                                effort == settings.llmReasoningEffort
                                ? null
                                : effort,
                          ),
                          onPressed: () {
                            unawaited(
                              _generate(
                                forceRegenerate:
                                    lensDiffersFromCache || newFloorDelta == 0,
                              ),
                            );
                          },
                        )
                      else
                        EditorialButton(
                          key: const Key('ai_summary_refresh'),
                          label: refreshLabel,
                          icon: FLucideIcons.refreshCw,
                          compact: true,
                          variant: refreshVariant,
                          onPressed: () {
                            unawaited(
                              _sendToExternalAi(
                                kind: ExternalHandoffKind.threadSummary,
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
              if (_currentHash != null &&
                  _currentHash != cachedSummary.promptHash)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                    child: EditorialStatusBanner(
                      tone: EditorialBannerTone.ai,
                      message: '提示词已更新，可重新生成',
                      actionLabel: showBodyRefresh ? null : '重新生成',
                      onAction: showBodyRefresh
                          ? null
                          : () => unawaited(_generate(forceRegenerate: true)),
                    ),
                  ),
                ),
              if (cachedSummary.auditSummary.isNotEmpty ||
                  cachedSummary.steps.isNotEmpty ||
                  (summaryTask?.resultSummary?.mode == cachedSummary.mode &&
                      summaryLedger != null &&
                      summaryLedger.steps.isNotEmpty)) ...<Widget>[
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: EditorialLiveStepLedger(
                    thumbnailBuilder: ReadingThumbnail.new,
                    key: ValueKey<String>(
                      'summary_ledger_${cachedSummary.threadId}_${cachedSummary.mode.name}_${cachedSummary.createdAt.millisecondsSinceEpoch}',
                    ),
                    phase: EditorialAiProgressPhase.completed,
                    headline: cachedSummary.auditSummary.isNotEmpty
                        ? cachedSummary.auditSummary
                        : (summaryLedger?.buildReceiptSummary() ?? '已完成脉络分析'),
                    receiptSummary: cachedSummary.auditSummary.isNotEmpty
                        ? cachedSummary.auditSummary
                        : (summaryLedger?.buildReceiptSummary() ?? ''),
                    steps: cachedSummary.steps.isNotEmpty
                        ? mapAiStepEntries(cachedSummary.steps)
                        : (summaryTask?.resultSummary?.mode ==
                                      cachedSummary.mode &&
                                  summaryLedger != null
                              ? mapAiStepEntries(summaryLedger.steps)
                              : const <EditorialLiveStep>[]),
                    elapsedMs: cachedSummary.elapsedMs > 0
                        ? cachedSummary.elapsedMs
                        : (summaryTask?.resultSummary?.mode ==
                                  cachedSummary.mode
                              ? (summaryLedger?.elapsedMs ?? 0)
                              : 0),
                    initiallyExpanded: false,
                  ),
                ),
              ],
              AiEditorialMarkdownView(
                markdown: cachedSummary.summaryMd,
                citationsByKey: _buildCitationsMap(
                  fromQa: false,
                  summaryPostIdsBySeq: cachedSummary.postIdsBySequence,
                  extraCitations: cachedSummary.citations,
                ),
                enableHoverPopover: false,
                compactFloorCitations: true,
                onSelectCitation: (c) =>
                    _lockCitation(c, cachedSummary.citations),
                onTapFloorCitation: (seq) => _handleCitationTap(
                  seq,
                  fromQa: false,
                  summaryPostIdsBySeq: cachedSummary.postIdsBySequence,
                ),
                onTapWebCitation: (_, citation) =>
                    citation?.onPrimaryAction?.call(),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Text(
                    '${cachedSummary.model} · 覆盖 ${cachedSummary.coveredPostCount} 楼$effortMeta$tokenInfo',
                    style: type.metaMono.copyWith(
                      fontSize: 10.5,
                      color: tokens.inkMuted,
                    ),
                  ),
                  InkWell(
                    key: const Key('summary_cached_external_handoff_link'),
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                    onTap: _handoffBusy
                        ? null
                        : () => unawaited(
                            _openExternalTargetPicker(
                              kind: ExternalHandoffKind.threadSummary,
                            ),
                          ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 2,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            '发外部 AI',
                            style: type.metaMono.copyWith(
                              fontSize: 10.5,
                              color: tokens.accentAi,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            FLucideIcons.arrowUpRight,
                            size: 11,
                            color: tokens.accentAi,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (summaryFollowups.isNotEmpty &&
                  (settings.isLlmConfigured ||
                      widget.providerBuilder != null)) ...<Widget>[
                Divider(height: 1, color: tokens.borderSubtle),
                const SizedBox(height: 12),
                _VerticalFollowupsSection(
                  key: const Key('summary_followups_section'),
                  heading: '继续追问本帖',
                  questions: summaryFollowups,
                  onTapQuestion: (q) {
                    _editing = null;
                    setState(() {
                      _activeTab = AiStudioTab.qa;
                      _lockedCitation = null;
                    });
                    unawaited(_askQuestion(q));
                  },
                  onLongPressQuestion: (q) {
                    unawaited(HapticFeedback.selectionClick());
                    setState(() {
                      _editing = null;
                      _activeTab = AiStudioTab.qa;
                      _lockedCitation = null;
                      _qaController.text = q;
                    });
                  },
                ),
              ],
            ],
          );
        },
      );
    }
    final bridge = ref.watch(externalAiHandoffBridgeProvider);
    final supportsAndroid = bridge.supportsAndroidIntentShare;
    final installedTargets =
        ref.watch(installedExternalAiTargetsProvider).asData?.value ??
        const <ExternalAiAppTarget>[];
    final preferredTarget = _resolvePreferredExternalTarget(
      settings,
      installedTargets,
    );
    final overLimit = _estimatedHandoffChars > kExternalHandoffTextCharLimit;

    if (!settings.isLlmConfigured && widget.providerBuilder == null) {
      final primaryLabel = _primaryExternalSummaryLabel(
        supportsAndroid: supportsAndroid,
        preferred: preferredTarget,
        overLimit: overLimit,
      );
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: SingleChildScrollView(
            controller: _summaryScrollController,
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: tokens.accentAiSoft,
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
                    border: Border.all(color: tokens.accentAiBorder),
                  ),
                  child: Icon(
                    FLucideIcons.sparkles,
                    size: 19,
                    color: tokens.accentAi,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  '提炼全帖核心脉络',
                  style: type.sectionHeading,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  '按「${_prompts.labelFor(_mode)}」视角整理全楼层，发给外部 AI 分析后复制回答即可自动归档。',
                  style: type.quoteBody.copyWith(color: tokens.inkMuted),
                  textAlign: TextAlign.center,
                ),
                if (_loadedPostsCount > 0 &&
                    _estimatedHandoffChars > 0) ...<Widget>[
                  const SizedBox(height: 10),
                  ExternalHandoffSpecBadge(
                    key: const Key('external_handoff_spec_badge'),
                    floorCount: _loadedPostsCount,
                    charCount: _estimatedHandoffChars,
                    isAndroid: supportsAndroid,
                  ),
                ],
                const SizedBox(height: 16),
                ExternalAiSplitButton(
                  key: const Key('external_summary_split_button'),
                  primaryKey: const Key('external_summary_primary_action'),
                  menuKey: const Key('external_summary_target_picker'),
                  primaryLabel: primaryLabel,
                  icon: supportsAndroid
                      ? FLucideIcons.share2
                      : (overLimit ? FLucideIcons.fileText : FLucideIcons.copy),
                  busy: _handoffBusy,
                  onPrimaryPressed: () => unawaited(
                    _sendToExternalAi(kind: ExternalHandoffKind.threadSummary),
                  ),
                  onChooseTarget: () => unawaited(
                    _openExternalTargetPicker(
                      kind: ExternalHandoffKind.threadSummary,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                InkWell(
                  key: const Key('external_summary_configure_key_link'),
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                  onTap: widget.onOpenSettings,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    child: Text(
                      '或 前往配置 API Key（解锁站内流式直读）',
                      textAlign: TextAlign.center,
                      style: type.uiLabel.copyWith(
                        fontSize: 12,
                        color: tokens.inkMuted,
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
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: SingleChildScrollView(
          controller: _summaryScrollController,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: tokens.accentAiSoft,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
                  border: Border.all(color: tokens.accentAiBorder),
                ),
                child: Icon(
                  FLucideIcons.sparkles,
                  size: 19,
                  color: tokens.accentAi,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                '提炼全帖核心脉络',
                style: type.sectionHeading,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                '按「${_prompts.labelFor(_mode)}」视角分析全楼层，生成带 [n] 精准溯源的出版级笔记。',
                style: type.quoteBody.copyWith(color: tokens.inkMuted),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              AiEffortSplitActionButton(
                selected: _effectiveSummaryEffort(settings),
                isLocalOverride: _summaryEffortOverride != null,
                effortKey: const Key('ai_summary_empty_effort_selector'),
                label: '开始 AI 总结',
                icon: FLucideIcons.sparkles,
                variant: EditorialButtonVariant.ai,
                compact: false,
                effortEnabled: !generating,
                actionEnabled: !generating,
                onEffortChanged: (effort) => setState(
                  () => _summaryEffortOverride =
                      effort == settings.llmReasoningEffort ? null : effort,
                ),
                onPressed: () => unawaited(_generate(forceRegenerate: false)),
              ),
              const SizedBox(height: 10),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 2,
                children: <Widget>[
                  InkWell(
                    key: const Key('byok_empty_external_handoff_link'),
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                    onTap: _handoffBusy
                        ? null
                        : () => unawaited(
                            _sendToExternalAi(
                              kind: ExternalHandoffKind.threadSummary,
                            ),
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
                              '或 ${_primaryExternalSummaryLabel(supportsAndroid: supportsAndroid, preferred: preferredTarget, overLimit: overLimit)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: type.uiLabel.copyWith(
                                fontSize: 12,
                                color: tokens.inkMuted,
                              ),
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            FLucideIcons.arrowUpRight,
                            size: 12,
                            color: tokens.inkMuted,
                          ),
                        ],
                      ),
                    ),
                  ),
                  Tooltip(
                    message: '选择外部 AI 目标',
                    child: InkWell(
                      key: const Key('byok_empty_external_target_picker'),
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rXs,
                      ),
                      onTap: _handoffBusy
                          ? null
                          : () => unawaited(
                              _openExternalTargetPicker(
                                kind: ExternalHandoffKind.threadSummary,
                              ),
                            ),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          FLucideIcons.chevronDown,
                          size: 13,
                          color: tokens.inkMuted,
                        ),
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

  Widget _buildQaBody(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    AppSettings settings, {
    required AiManagedTask? qaTask,
    required AiManagedTask? followupsTask,
    required bool qaGenerating,
    required bool qaRefreshingFollowups,
    required bool keyboardOpen,
  }) {
    final orchestrator = ref.read(aiTaskOrchestratorProvider.notifier);
    final activeQaTask = qaRefreshingFollowups ? followupsTask : qaTask;
    final qaLedger = activeQaTask?.ledger;
    final qaProgress =
        activeQaTask?.stageProgress ??
        const AiStageProgress(
          stepIndex: 1,
          totalSteps: 2,
          fraction: 0,
          title: '整理追问上下文',
          detail: '读取本地缓存',
        );
    final qaActiveQuestion = qaTask?.activeQuestion ?? '';
    final qaStreamBuffer = qaTask != null && qaTask.isRunning
        ? orchestrator.streamBufferFor(qaTask.id)
        : null;
    if (_qaTurns.isEmpty &&
        !qaGenerating &&
        !settings.isLlmConfigured &&
        widget.providerBuilder == null) {
      if (_focusedPostId != null) {
        final bridge = ref.watch(externalAiHandoffBridgeProvider);
        final supportsAndroid = bridge.supportsAndroidIntentShare;
        final installedTargets =
            ref.watch(installedExternalAiTargetsProvider).asData?.value ??
            const <ExternalAiAppTarget>[];
        final preferredTarget = _resolvePreferredExternalTarget(
          settings,
          installedTargets,
        );
        final floorLabel = _focusedFloor != null
            ? '聚焦 #$_focusedFloor 楼'
            : '聚焦选中楼层';
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: SingleChildScrollView(
              controller: _qaScrollController,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.accentAiSoft,
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rPill,
                      ),
                      border: Border.all(color: tokens.accentAiBorder),
                    ),
                    child: Text(
                      floorLabel,
                      style: type.metaMono.copyWith(
                        fontSize: 11,
                        color: tokens.accentAi,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '单楼外部 AI 聚焦解读',
                    style: type.sectionHeading,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '已打包目标楼层与引用上下文，发送至外部 AI 解读后复制回答，切回自动归档为追问记录。',
                    style: type.quoteBody.copyWith(color: tokens.inkMuted),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  ExternalAiSplitButton(
                    key: const Key('external_floor_split_button'),
                    primaryKey: const Key('external_floor_primary_action'),
                    menuKey: const Key('external_floor_target_picker'),
                    primaryLabel: _primaryExternalFloorLabel(
                      supportsAndroid: supportsAndroid,
                      preferred: preferredTarget,
                      floor: _focusedFloor,
                    ),
                    icon: supportsAndroid
                        ? FLucideIcons.share2
                        : FLucideIcons.copy,
                    busy: _handoffBusy,
                    onPrimaryPressed: () => unawaited(
                      _sendToExternalAi(kind: ExternalHandoffKind.singleFloor),
                    ),
                    onChooseTarget: () => unawaited(
                      _openExternalTargetPicker(
                        kind: ExternalHandoffKind.singleFloor,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  InkWell(
                    key: const Key('external_floor_configure_key_link'),
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                    onTap: widget.onOpenSettings,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      child: Text(
                        '前往配置模型',
                        style: type.uiLabel.copyWith(
                          fontSize: 12,
                          color: tokens.inkMuted,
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
      return EditorialEmptyState(
        icon: FLucideIcons.messageSquare,
        title: '配置模型后即可追问本帖',
        subtitle: '所有回答严格基于帖子楼层内容，并附可点击 [n] 溯源芯片。',
        actionLabel: '前往配置模型',
        onAction: widget.onOpenSettings,
      );
    }

    final summaryQuestions = _cached?.suggestedFollowups ?? const <String>[];
    final suggestions = summaryQuestions.isNotEmpty
        ? summaryQuestions
        : ThreadQaService.suggestedQuestions(
            contributed: ref
                .watch(boardIntelligenceProvider)
                .starterQuestions(_boardId),
          );
    final followups = _session?.suggestedFollowups ?? const <String>[];

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportHeight = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : 360.0;
        final activeTurnMinHeight = (qaGenerating && !qaRefreshingFollowups)
            ? (viewportHeight - 24).clamp(160.0, 900.0)
            : 0.0;

        return Stack(
          children: <Widget>[
            NotificationListener<ScrollNotification>(
              onNotification: _handleQaScrollNotification,
              child: ListView(
                controller: _qaScrollController,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 26),
                children: <Widget>[
                  if (_qaTurns.isEmpty && !qaGenerating) ...<Widget>[
                    Text('基于本帖内容推荐追问', style: type.microCaps),
                    const SizedBox(height: 10),
                    for (final q in suggestions) ...<Widget>[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: TactilePress(
                          child: DejavuSurface(
                            color: tokens.bgCanvas,
                            child: InkWell(
                              onTap: () => unawaited(_askQuestion(q)),
                              onLongPress: () {
                                unawaited(HapticFeedback.selectionClick());
                                setState(() {
                                  _editing = null;
                                  _qaController.text = q;
                                });
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 13,
                                  vertical: 11,
                                ),
                                child: Row(
                                  children: <Widget>[
                                    Icon(
                                      FLucideIcons.sparkles,
                                      size: 13.5,
                                      color: tokens.accentAi,
                                    ),
                                    const SizedBox(width: 9),
                                    Expanded(
                                      child: Text(
                                        q,
                                        style: type.uiLabel.copyWith(
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                    Icon(
                                      FLucideIcons.arrowUpRight,
                                      size: 14,
                                      color: tokens.inkMuted,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                  if (_session != null && _newQaFloors > 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rSm,
                        ),
                        child: EditorialStatusBanner(
                          tone: EditorialBannerTone.ai,
                          message: '帖子新增 +$_newQaFloors 楼，新追问将自动纳入最新楼层',
                        ),
                      ),
                    ),
                  for (final (index, turn) in _qaTurns.indexed) ...<Widget>[
                    _QaQuestionBubble(
                      question: turn.question,
                      focusedFloor: turn.focusedFloor,
                    ),
                    const SizedBox(height: 8),
                    DejavuSurface(
                      color: tokens.bgCanvas,
                      child: Container(
                        decoration: BoxDecoration(
                          border: Border(
                            left: BorderSide(
                              width: 2.5,
                              color: tokens.accentAi.withValues(
                                alpha: tokens.isDark ? 0.55 : 0.42,
                              ),
                            ),
                          ),
                        ),
                        padding: const EdgeInsets.fromLTRB(13, 12, 13, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            if (turn.auditSummary.isNotEmpty ||
                                turn.steps.isNotEmpty) ...<Widget>[
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: EditorialLiveStepLedger(
                                  thumbnailBuilder: ReadingThumbnail.new,
                                  key: ValueKey<String>(
                                    'qa_turn_ledger_${turn.id.isNotEmpty ? turn.id : index}',
                                  ),
                                  phase: EditorialAiProgressPhase.completed,
                                  headline: turn.auditSummary.isNotEmpty
                                      ? turn.auditSummary
                                      : '已完成回答',
                                  receiptSummary: turn.auditSummary,
                                  steps: mapAiStepEntries(turn.steps),
                                  elapsedMs: turn.elapsedMs,
                                  initiallyExpanded: false,
                                ),
                              ),
                            ],
                            AiEditorialMarkdownView(
                              markdown: turn.answer,
                              citationsByKey: _buildCitationsMap(
                                fromQa: true,
                                extraCitations: turn.citations,
                              ),
                              enableHoverPopover: false,
                              compactFloorCitations: true,
                              onSelectCitation: (c) =>
                                  _lockCitation(c, turn.citations),
                              onTapFloorCitation: (seq) =>
                                  _handleCitationTap(seq, fromQa: true),
                              onTapWebCitation: (_, citation) =>
                                  citation?.onPrimaryAction?.call(),
                            ),
                            if (!qaGenerating) ...<Widget>[
                              const SizedBox(height: 8),
                              Divider(height: 1, color: tokens.borderSubtle),
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 4,
                                runSpacing: 4,
                                alignment: WrapAlignment.end,
                                children: <Widget>[
                                  EditorialButton(
                                    label: '编辑重问',
                                    icon: FLucideIcons.pencil,
                                    compact: true,
                                    variant: EditorialButtonVariant.ghost,
                                    onPressed: () {
                                      unawaited(
                                        HapticFeedback.selectionClick(),
                                      );
                                      setState(() {
                                        _editing = index;
                                        _qaController.text = turn.question;
                                      });
                                    },
                                  ),
                                  EditorialButton(
                                    label: _copiedTurnIndex == index
                                        ? '已复制'
                                        : '复制',
                                    icon: _copiedTurnIndex == index
                                        ? FLucideIcons.check
                                        : FLucideIcons.copy,
                                    compact: true,
                                    variant: EditorialButtonVariant.ghost,
                                    onPressed: () {
                                      unawaited(
                                        Clipboard.setData(
                                          ClipboardData(text: turn.answer),
                                        ),
                                      );
                                      unawaited(HapticFeedback.lightImpact());
                                      _markCopied(turnIndex: index);
                                    },
                                  ),
                                  EditorialButton(
                                    label: '重新生成',
                                    icon: FLucideIcons.refreshCw,
                                    compact: true,
                                    variant: EditorialButtonVariant.ghost,
                                    onPressed: () => _askQuestion(
                                      turn.question,
                                      index: index,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],

                  // Active generating turn: Question bubble -> Frameless Ledger
                  // -> Streaming answer, all in one coherent visual unit with
                  // Turn-Top Pinning clearance.
                  if (qaGenerating && !qaRefreshingFollowups && qaTask != null)
                    ConstrainedBox(
                      key: _activeTurnKey,
                      constraints: BoxConstraints(
                        minHeight: activeTurnMinHeight,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          _QaQuestionBubble(
                            key: const Key('qa_active_question_bubble'),
                            question: qaActiveQuestion,
                            focusedFloor: qaTask.focusedFloor ?? _focusedFloor,
                          ),
                          const SizedBox(height: 10),
                          _buildLedger(
                            key: const Key('qa_active_step_ledger'),
                            ledger: qaLedger,
                            fallbackProgress: qaProgress,
                            running: true,
                            liveElapsedMs: qaTask.liveElapsedMs(
                              DateTime.now().toUtc().millisecondsSinceEpoch,
                            ),
                            onStop: _cancelQaGeneration,
                            onSkipTool: (tool) =>
                                orchestrator.requestSkipTool(qaTask.id, tool),
                          ),
                          const SizedBox(height: 10),
                          DejavuSurface(
                            color: tokens.bgCanvas,
                            padding: const EdgeInsets.all(13),
                            child: qaStreamBuffer != null
                                ? StreamingAiMarkdown(
                                    buffer: qaStreamBuffer,
                                    placeholder: const Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        EditorialPulseSkeleton(
                                          width: 140,
                                          height: 12,
                                        ),
                                        SizedBox(height: 8),
                                        EditorialPulseSkeleton(height: 12),
                                      ],
                                    ),
                                  )
                                : (qaTask.streamedText.isNotEmpty
                                      ? AiEditorialMarkdownView(
                                          markdown: qaTask.streamedText,
                                          isStreaming: true,
                                        )
                                      : const Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: <Widget>[
                                            EditorialPulseSkeleton(
                                              width: 140,
                                              height: 12,
                                            ),
                                            SizedBox(height: 8),
                                            EditorialPulseSkeleton(height: 12),
                                          ],
                                        )),
                          ),
                        ],
                      ),
                    )
                  else if (qaGenerating &&
                      qaRefreshingFollowups &&
                      followupsTask != null) ...<Widget>[
                    _buildLedger(
                      key: const Key('qa_active_step_ledger'),
                      ledger: qaLedger,
                      fallbackProgress: qaProgress,
                      running: true,
                      liveElapsedMs: followupsTask.liveElapsedMs(
                        DateTime.now().toUtc().millisecondsSinceEpoch,
                      ),
                      onStop: _cancelQaGeneration,
                      onSkipTool: (tool) =>
                          orchestrator.requestSkipTool(followupsTask.id, tool),
                    ),
                    const SizedBox(height: 12),
                  ],

                  // Vertical one-question-per-row followups (hidden when soft keyboard is up)
                  if (_qaTurns.isNotEmpty &&
                      !qaGenerating &&
                      !keyboardOpen) ...<Widget>[
                    _VerticalFollowupsSection(
                      key: const Key('qa_followups_strip'),
                      heading: '继续追问',
                      questions: followups,
                      onTapQuestion: (q) {
                        _editing = null;
                        unawaited(_askQuestion(q));
                      },
                      onLongPressQuestion: (q) {
                        unawaited(HapticFeedback.selectionClick());
                        setState(() {
                          _editing = null;
                          _qaController.text = q;
                        });
                      },
                      onRefresh: () => _askQuestion('换一批', refresh: true),
                    ),
                  ],
                ],
              ),
            ),

            // Soft 20px linear bottom fade scrim to avoid hard clipping above composer
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 20,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        tokens.bgSurface.withValues(alpha: 0.0),
                        tokens.bgSurface,
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Restrained "↓ 回到最新回复" floating pill when user detached to read history
            if (_qaUserDetached && (_qaTurns.isNotEmpty || qaGenerating))
              Positioned(
                left: 0,
                right: 0,
                bottom: 10,
                child: Center(
                  child: EditorialFloatingPill(
                    key: const Key('qa_back_to_latest_pill'),
                    label: '回到最新回复',
                    icon: FLucideIcons.arrowDown,
                    accentColor: tokens.accentAi,
                    onTap: () => _scrollQaToBottom(animated: true),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// Bridge α: permanent single-line direct-ask bar anchored at the bottom of
  /// the Summary tab (or compact cancel bar while generating summary).
  /// Hidden when no LLM endpoint is configured (external-AI-only users) so
  /// they don't see an inert disabled input bar occupying mobile sheet space.
  Widget _buildSummaryBridgeFooter(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    AppSettings settings, {
    required bool generating,
  }) {
    final hasInAppLlm =
        settings.isLlmConfigured || widget.providerBuilder != null;
    if (!generating && !hasInAppLlm) {
      return const SizedBox.shrink();
    }
    final canAsk = !generating && !_loadingCache && hasInAppLlm;

    return Container(
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(top: BorderSide(color: tokens.borderSubtle)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: DejavuLayoutProfile.of(context).isShortViewport
              ? const EdgeInsets.fromLTRB(10, 5, 10, 6)
              : const EdgeInsets.fromLTRB(12, 8, 12, 10),
          child: generating
              ? Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '生成中 · 可随时安全中断',
                        style: type.metaMono.copyWith(
                          color: tokens.inkSecondary,
                        ),
                      ),
                    ),
                    EditorialButton(
                      key: const Key('ai_summary_cancel'),
                      label: '停止生成',
                      icon: FLucideIcons.square,
                      compact: true,
                      variant: EditorialButtonVariant.subtle,
                      onPressed: _cancelGeneration,
                    ),
                  ],
                )
              : Row(
                  children: <Widget>[
                    Expanded(
                      child: TextField(
                        key: const Key('ai_summary_bridge_input'),
                        controller: _bridgeController,
                        enabled: canAsk,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _submitBridgeQuestion(),
                        style: type.uiLabel.copyWith(fontSize: 13),
                        decoration: InputDecoration(
                          hintText: '看完总结有细节想核对？直接追问本帖…',
                          hintStyle: TextStyle(
                            color: tokens.inkMuted,
                            fontSize: 12.5,
                          ),
                          filled: true,
                          fillColor: tokens.bgSubtle.withValues(
                            alpha: tokens.isDark ? 0.85 : 0.72,
                          ),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8.5,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rPill,
                            ),
                            borderSide: BorderSide(color: tokens.borderSubtle),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rPill,
                            ),
                            borderSide: BorderSide(color: tokens.borderSubtle),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rPill,
                            ),
                            borderSide: BorderSide(
                              color: tokens.accentAi,
                              width: 1.25,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _MorphingActionButton(
                      key: const Key('ai_summary_bridge_send'),
                      generating: false,
                      active: canAsk && _bridgeHasText,
                      enabled: canAsk && _bridgeHasText,
                      onSend: _submitBridgeQuestion,
                      onStop: () {},
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  /// Docked Two-Row Auto-Grow Composer with morphing action slot.
  /// Hidden when no LLM endpoint is configured so no-key external-AI users see
  /// a clean focused single-floor handoff without an inert disabled composer.
  Widget _buildQaComposerFooter(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    AppSettings settings, {
    required bool qaGenerating,
    required bool keyboardOpen,
  }) {
    final hasInAppLlm =
        settings.isLlmConfigured || widget.providerBuilder != null;
    if (!qaGenerating && !hasInAppLlm) {
      return const SizedBox.shrink();
    }
    final canAsk = !qaGenerating && !_loadingCache && hasInAppLlm;
    final isDesktop = DejavuMotion.isDesktopPlatform();

    final focusPill = Container(
      key: const Key('ai_qa_focused_floor_pill'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: tokens.accentAiSoft,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
        border: Border.all(color: tokens.accentAiBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Flexible(
            child: Text(
              _imageFocus != null
                  ? '✦ 聚焦 #${_focusedFloor ?? '–'} 楼 · 图 ${_imageFocus!.imageIndex}'
                  : _focusedFloor != null
                  ? '聚焦 #$_focusedFloor 楼'
                  : '聚焦选中楼层',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type.metaMono.copyWith(
                fontSize: 10.5,
                color: tokens.accentAi,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 4),
          GestureDetector(
            onTap: () => setState(() {
              _imageFocus = null;
              _focusedPostId = null;
              _focusedFloor = null;
            }),
            child: Icon(FLucideIcons.x, size: 12, color: tokens.accentAi),
          ),
        ],
      ),
    );
    final handoff = InkWell(
      key: const Key('byok_focused_floor_external_handoff_link'),
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
      onTap: _handoffBusy
          ? null
          : () => unawaited(
              _sendToExternalAi(kind: ExternalHandoffKind.singleFloor),
            ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3.5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Flexible(
              child: Text(
                '发外部 AI 解读',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.metaMono.copyWith(
                  fontSize: 10.5,
                  color: tokens.accentAi,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 2),
            Icon(FLucideIcons.arrowUpRight, size: 11, color: tokens.accentAi),
          ],
        ),
      ),
    );

    return Container(
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(top: BorderSide(color: tokens.borderSubtle)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(12, 8, 12, keyboardOpen ? 6 : 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (_editing != null && !qaGenerating) ...<Widget>[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.accentAiSoft,
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                    border: Border.all(color: tokens.accentAiBorder),
                  ),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            FLucideIcons.pencil,
                            size: 11.5,
                            color: tokens.accentAi,
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              '重问第 ${_editing! + 1} 轮 · 成功后替换后续对话',
                              style: type.metaMono.copyWith(
                                fontSize: 10.5,
                                color: tokens.accentAi,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      EditorialButton(
                        label: '取消编辑',
                        compact: true,
                        variant: EditorialButtonVariant.ghost,
                        onPressed: () => setState(() {
                          _editing = null;
                          _qaController.clear();
                        }),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
              ],
              // Two-row docked composer container
              AnimatedContainer(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : DejavuMotion.micro(context),
                curve: DejavuMotion.microCurve,
                decoration: BoxDecoration(
                  color: tokens.bgCanvas,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
                  border: Border.all(
                    color: _qaInputFocused
                        ? tokens.accentAi
                        : _qaHasText
                        ? tokens.borderStrong
                        : tokens.borderSubtle,
                    width: _qaInputFocused ? 1.25 : 1.0,
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // Row 1: Full-width auto-grow multiline TextField (1–4 lines)
                    Focus(
                      onKeyEvent: isDesktop
                          ? (node, event) {
                              if (event is KeyDownEvent &&
                                  (event.logicalKey ==
                                          LogicalKeyboardKey.enter ||
                                      event.logicalKey ==
                                          LogicalKeyboardKey.numpadEnter) &&
                                  !HardwareKeyboard.instance.isShiftPressed &&
                                  !_qaController.value.composing.isValid) {
                                if (canAsk && _qaHasText) {
                                  unawaited(_askQuestion(_qaController.text));
                                }
                                return KeyEventResult.handled;
                              }
                              return KeyEventResult.ignored;
                            }
                          : null,
                      child: TextField(
                        key: const Key('ai_qa_input'),
                        focusNode: _qaInputFocusNode,
                        controller: _qaController,
                        enabled: canAsk,
                        minLines: 1,
                        maxLines: 4,
                        keyboardType: TextInputType.multiline,
                        textInputAction: isDesktop
                            ? TextInputAction.newline
                            : TextInputAction.send,
                        onSubmitted: isDesktop
                            ? null
                            : (value) => unawaited(_askQuestion(value)),
                        style: type.uiLabel.copyWith(
                          fontSize: 13.5,
                          height: 1.45,
                        ),
                        decoration: InputDecoration(
                          hintText: _editing == null
                              ? '追问本帖任意细节（附 [n] 溯源）…'
                              : '编辑第 ${_editing! + 1} 轮问题',
                          hintStyle: TextStyle(
                            color: tokens.inkMuted,
                            fontSize: 12.5,
                          ),
                          filled: false,
                          isDense: true,
                          contentPadding: const EdgeInsets.fromLTRB(
                            12,
                            10,
                            12,
                            9,
                          ),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          disabledBorder: InputBorder.none,
                        ),
                      ),
                    ),
                    Divider(height: 1, color: tokens.borderSubtle),
                    // Row 2: Compact tool footer (optional focus pill + right M1 split send/stop)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                      child: LayoutBuilder(
                        builder: (context, box) {
                          final stackFocus =
                              _imageFocus != null &&
                              box.maxWidth <
                                  MediaQuery.textScalerOf(context).scale(246);
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (stackFocus)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: focusPill,
                                ),
                              Row(
                                children: <Widget>[
                                  Expanded(
                                    child: _focusedPostId == null
                                        ? const SizedBox.shrink()
                                        : Wrap(
                                            spacing: 6,
                                            runSpacing: 4,
                                            crossAxisAlignment:
                                                WrapCrossAlignment.center,
                                            children: <Widget>[
                                              if (!stackFocus) focusPill,
                                              handoff,
                                            ],
                                          ),
                                  ),
                                  const SizedBox(width: 8),
                                  AiEffortSplitSendButton(
                                    selected: _effectiveQaEffort(settings),
                                    isLocalOverride: _qaEffortOverride != null,
                                    onEffortChanged: (effort) => setState(
                                      () => _qaEffortOverride =
                                          effort == settings.llmReasoningEffort
                                          ? null
                                          : effort,
                                    ),
                                    canSend: canAsk && _qaHasText,
                                    generating: qaGenerating,
                                    effortKey: const Key(
                                      'ai_qa_effort_selector',
                                    ),
                                    sendKey: const Key('ai_qa_send'),
                                    stopKey: const Key('ai_qa_cancel'),
                                    onSend: () => unawaited(
                                      _askQuestion(_qaController.text),
                                    ),
                                    onStop: _cancelQaGeneration,
                                  ),
                                ],
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact two-mode switcher in the single-row AI Studio header (`脉络总结` / `追问本帖 N`).
class _CompactModeSwitcher extends StatelessWidget {
  const _CompactModeSwitcher({
    required this.tight,
    required this.activeTab,
    required this.qaTurnCount,
    required this.onChanged,
  });

  final bool tight;
  final AiStudioTab activeTab;
  final int qaTurnCount;
  final ValueChanged<AiStudioTab> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);

    Widget buildTab({
      required AiStudioTab tab,
      required String label,
      int badgeCount = 0,
    }) {
      final selected = activeTab == tab;
      return InkWell(
        onTap: () => onChanged(tab),
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        child: AnimatedContainer(
          duration: reduce ? Duration.zero : DejavuMotion.micro(context),
          curve: DejavuMotion.microCurve,
          padding: EdgeInsets.symmetric(horizontal: tight ? 4 : 9, vertical: 5),
          decoration: BoxDecoration(
            color: selected ? tokens.bgSurface : Colors.transparent,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            border: Border.all(
              color: selected ? tokens.accentAiBorder : Colors.transparent,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                label,
                style: type.uiLabel.copyWith(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? tokens.accentAi : tokens.inkSecondary,
                ),
              ),
              if (badgeCount > 0) ...<Widget>[
                const SizedBox(width: 4),
                Text(
                  '$badgeCount',
                  style: type.metaMono.copyWith(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: selected ? tokens.accentAi : tokens.inkMuted,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: tokens.bgSubtle,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm + 2),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          buildTab(tab: AiStudioTab.summary, label: '脉络总结'),
          const SizedBox(width: 2),
          buildTab(tab: AiStudioTab.qa, label: '追问本帖', badgeCount: qaTurnCount),
        ],
      ),
    );
  }
}

/// Borderless editorial underline lens tab for Summary mode.
class _UnderlineLensTab extends StatelessWidget {
  const _UnderlineLensTab({
    required this.label,
    required this.selected,
    required this.onTap,
    this.hasCached = false,
    this.isRunning = false,
    super.key,
  });

  final String label;
  final bool selected;
  final bool hasCached;
  final bool isRunning;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);

    return InkWell(
      onTap: onTap == null
          ? null
          : () {
              unawaited(HapticFeedback.selectionClick());
              onTap!();
            },
      child: AnimatedContainer(
        duration: reduce ? Duration.zero : DejavuMotion.micro(context),
        curve: DejavuMotion.microCurve,
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? tokens.accentAi : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              label,
              style: type.uiLabel.copyWith(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? tokens.accentAi : tokens.inkSecondary,
              ),
            ),
            if (isRunning) ...<Widget>[
              const SizedBox(width: 4),
              AiStatusBreathingDot(
                running: true,
                color: tokens.accentAi,
                size: 5.5,
              ),
            ] else if (hasCached && !selected) ...<Widget>[
              const SizedBox(width: 4),
              Container(
                width: 4.5,
                height: 4.5,
                decoration: BoxDecoration(
                  color: tokens.accentAi.withValues(alpha: 0.7),
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Same-slot morphing composer action control:
/// - Empty idle: quiet muted circle with up arrow
/// - Has text: 140ms lit `accentAi` solid circle with `inkOnAccent` arrow
/// - Generating: morphs in-place into compact rounded-rect `■ 停止`
class _MorphingActionButton extends StatelessWidget {
  const _MorphingActionButton({
    required this.generating,
    required this.active,
    required this.enabled,
    required this.onSend,
    required this.onStop,
    super.key,
  });

  final bool generating;
  final bool active;
  final bool enabled;
  final VoidCallback onSend;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final dur = reduce ? Duration.zero : const Duration(milliseconds: 140);

    if (generating) {
      return TactilePress(
        child: Material(
          color: tokens.bgSubtle,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            side: BorderSide(color: tokens.borderStrong),
          ),
          child: InkWell(
            onTap: onStop,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(FLucideIcons.square, size: 11, color: tokens.inkPrimary),
                  const SizedBox(width: 5),
                  Text(
                    '停止',
                    style: type.uiLabel.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: tokens.inkPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return TactilePress(
      enabled: enabled && active,
      child: AnimatedContainer(
        duration: dur,
        curve: DejavuMotion.microCurve,
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: active ? tokens.accentAi : tokens.bgSubtle,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
          border: Border.all(
            color: active ? tokens.accentAi : tokens.borderSubtle,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: enabled ? onSend : null,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
            child: Center(
              child: Icon(
                FLucideIcons.arrowUp,
                size: 15.5,
                color: active ? tokens.inkOnAccent : tokens.inkMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StudioThreadCitation extends EditorialCitationData {
  _StudioThreadCitation(
    EditorialCitationData data,
    this.tid,
    this.floor,
    VoidCallback open,
  ) : super(
        key: data.key,
        voice: data.voice,
        code: data.code,
        title: data.title,
        meta: data.meta,
        excerpt: floor == null ? data.excerpt : '',
        primaryActionLabel: data.primaryActionLabel,
        onPrimaryAction: open,
      );
  final String tid;
  final int? floor;
}

/// Docked click-to-lock citation bar anchored above the composer / bridge bar
/// inside the narrow AI sidebar, avoiding hover popover flicker and prose reflow.
class _DockedCitationBar extends ConsumerWidget {
  const _DockedCitationBar({required this.citation, required this.onClose});

  final EditorialCitationData citation;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    if (citation.imageKey != null) {
      return ImageEvidenceDock(citation, onClose: onClose);
    }
    final excerpt = switch (citation) {
      _StudioThreadCitation(:final tid, floor: final floor?) =>
        ref.watch(citationFloorExcerptProvider((tid, floor))).asData?.value ??
            '',
      _ => citation.excerpt,
    };
    final (fg, soft, border) = resolveCitationColors(tokens, citation.voice);
    final primaryLabel = citation.primaryActionLabel.isNotEmpty
        ? citation.primaryActionLabel
        : citation.defaultPrimaryLabel;

    return Container(
      key: Key('docked_citation_bar_${citation.key}'),
      decoration: BoxDecoration(
        color: tokens.bgCanvas,
        border: Border(
          top: BorderSide(
            color: tokens.isDark ? tokens.floatingTopHighlight : border,
          ),
          left: BorderSide(color: fg, width: 2.5),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(12, 9, 8, 9),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 1.5,
                ),
                decoration: BoxDecoration(
                  color: soft,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                  border: Border.all(color: border),
                ),
                child: Text(
                  citation.kickerLabel,
                  style: type.metaMono.copyWith(
                    fontSize: 10.5,
                    color: fg,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (citation.meta.isNotEmpty) ...<Widget>[
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    citation.meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.metaMono.copyWith(
                      fontSize: 10.5,
                      color: tokens.inkMuted,
                    ),
                  ),
                ),
              ] else
                const Spacer(),
              InkWell(
                key: const Key('docked_citation_close'),
                onTap: onClose,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(FLucideIcons.x, size: 14, color: tokens.inkMuted),
                ),
              ),
            ],
          ),
          if (citation.title.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              citation.title.trim(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type.uiLabel.copyWith(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: tokens.inkPrimary,
              ),
            ),
          ],
          if (excerpt.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              excerpt.trim(),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: type.quoteBody.copyWith(
                fontSize: 12,
                color: tokens.inkSecondary,
                height: 1.45,
              ),
            ),
          ],
          if (citation.onPrimaryAction != null ||
              citation.onSecondaryAction != null) ...<Widget>[
            const SizedBox(height: 7),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              alignment: WrapAlignment.end,
              children: <Widget>[
                if (citation.onSecondaryAction != null &&
                    citation.secondaryActionLabel != null)
                  EditorialButton(
                    key: const Key('docked_citation_secondary'),
                    label: citation.secondaryActionLabel!,
                    compact: true,
                    variant: EditorialButtonVariant.subtle,
                    onPressed: citation.onSecondaryAction,
                  ),
                if (citation.onPrimaryAction != null)
                  EditorialButton(
                    key: const Key('docked_citation_primary'),
                    label: primaryLabel,
                    compact: true,
                    variant: citation.voice == EditorialCitationVoice.thread
                        ? EditorialButtonVariant.primary
                        : EditorialButtonVariant.ai,
                    onPressed: () {
                      onClose();
                      citation.onPrimaryAction!.call();
                    },
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Compact editorial one-question-per-row followup list (with optional
/// refresh action for Q&A sessions; hidden automatically when keyboard opens).
class _VerticalFollowupsSection extends StatelessWidget {
  const _VerticalFollowupsSection({
    required this.heading,
    required this.questions,
    required this.onTapQuestion,
    required this.onLongPressQuestion,
    this.onRefresh,
    super.key,
  });

  final String heading;
  final List<String> questions;
  final ValueChanged<String> onTapQuestion;
  final ValueChanged<String> onLongPressQuestion;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(FLucideIcons.sparkles, size: 12, color: tokens.accentAi),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                heading,
                style: type.microCaps.copyWith(color: tokens.accentAi),
              ),
            ),
            if (onRefresh != null)
              Tooltip(
                message: '换一批',
                child: InkWell(
                  key: const Key('qa_followups_refresh'),
                  onTap: onRefresh,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 3,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          FLucideIcons.refreshCw,
                          size: 11.5,
                          color: tokens.inkSecondary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '换一批',
                          style: type.metaMono.copyWith(
                            fontSize: 10.5,
                            color: tokens.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (questions.isEmpty)
          Text(
            '点击右侧「换一批」获取新的追问角度',
            style: type.metaMono.copyWith(fontSize: 11, color: tokens.inkMuted),
          )
        else
          for (var i = 0; i < questions.length; i++) ...<Widget>[
            TactilePress(
              child: Material(
                color: tokens.bgCanvas,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  side: BorderSide(color: tokens.borderSubtle),
                ),
                child: InkWell(
                  onTap: () => onTapQuestion(questions[i]),
                  onLongPress: () => onLongPressQuestion(questions[i]),
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 8.5,
                    ),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            questions[i],
                            style: type.uiLabel.copyWith(
                              fontSize: 12.5,
                              height: 1.38,
                              color: tokens.inkPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(
                          FLucideIcons.arrowUpRight,
                          size: 13.5,
                          color: tokens.accentAi,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (i < questions.length - 1) const SizedBox(height: 6),
          ],
      ],
    );
  }
}

class _QaQuestionBubble extends StatelessWidget {
  const _QaQuestionBubble({
    required this.question,
    this.focusedFloor,
    super.key,
  });

  final String question;
  final int? focusedFloor;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 300),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: tokens.accentAiSoft,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(DejavuThemeTokens.rMd),
            topRight: Radius.circular(DejavuThemeTokens.rMd),
            bottomLeft: Radius.circular(DejavuThemeTokens.rMd),
            bottomRight: Radius.circular(DejavuThemeTokens.rXs),
          ),
          border: Border.all(color: tokens.accentAiBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (focusedFloor != null) ...<Widget>[
              Text(
                '参考 #$focusedFloor 楼',
                style: type.metaMono.copyWith(
                  fontSize: 10,
                  color: tokens.accentAi,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
            ],
            Text(
              question,
              style: type.uiLabel.copyWith(
                fontSize: 13,
                color: tokens.inkPrimary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
