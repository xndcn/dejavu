import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ai_task_orchestrator.dart';
import '../../core/providers.dart';
import '../../core/settings_state.dart';
import '../debug/debug_ai_run_inspector.dart';
import '../settings/settings_subpages.dart' show AiEngineSettingsPage;
import '../search/contextual_find_bar.dart';
import 'ai_studio_ui_bridge.dart';
import '../../core/forum_link_router.dart';
import 'ai_task_companion_widgets.dart';
import 'intelligence_hub_widgets.dart';
import 'markdown_editorial_view.dart';
import 'streaming_markdown.dart';

/// Top-level two-pillar navigation inside the unified AI Intelligence Hub:
/// - `daily`  (日报：今日活版时间轴 + 历史日双 Tab「活版时间轴 / 个人回顾」)
/// - `dossiers` (专题：持续追踪专题 + 一次性深度调研)
enum IntelligenceHubTab {
  daily('日报', FLucideIcons.newspaper),
  dossiers('专题', FLucideIcons.layers);

  const IntelligenceHubTab(this.title, this.icon);
  final String title;
  final IconData icon;
}

class _IntelligenceTabNotifier extends Notifier<IntelligenceHubTab> {
  @override
  IntelligenceHubTab build() => IntelligenceHubTab.daily;
  void set(IntelligenceHubTab tab) => state = tab;
}

final activeIntelligenceTabProvider =
    NotifierProvider<_IntelligenceTabNotifier, IntelligenceHubTab>(
      _IntelligenceTabNotifier.new,
    );

enum _HistoricalSubTab { timeline, recap }

class IntelligenceHubPage extends ConsumerStatefulWidget {
  const IntelligenceHubPage({
    required this.onOpenThread,
    required this.onOpenSettings,
    this.providerBuilder,
    super.key,
  });

  final ValueChanged<ThreadSelection> onOpenThread;
  final VoidCallback onOpenSettings;
  final LlmProviderBuilder? providerBuilder;

  @override
  ConsumerState<IntelligenceHubPage> createState() =>
      _IntelligenceHubPageState();
}

class _IntelligenceHubPageState extends ConsumerState<IntelligenceHubPage> {
  late final DateTime _now = DateTime.now();
  late final List<String> _dates = <String>[
    for (var i = 0; i < 14; i++)
      localDateKey(DateTime(_now.year, _now.month, _now.day - i)),
  ];
  _HistoricalSubTab _historicalTab = _HistoricalSubTab.timeline;

  final Set<String> _datesWithFootprint = <String>{};
  LivingArtifact? _dailyArtifact;
  List<LivingArtifact> _dossiers = const <LivingArtifact>[];

  // Per-turn independent trajectory expansion state (`turn.id` -> expanded).
  final Map<String, bool> _qaTurnLedgerExpanded = <String, bool>{};

  // Per-node independent trajectory expansion state (`entry.id` -> expanded).
  final Map<String, bool> _nodeLedgerExpanded = <String, bool>{};
  bool _recapLedgerExpanded = false;
  bool _dossierLedgerExpanded = false;
  bool _footprintLedgerExpanded = true; // Default expanded per spec!

  // Sources drawer (default collapsed on desktop!) + bidirectional focus state.
  bool _sourcesDrawerOpen = false;
  String? _focusedSourceKey;
  EditorialCitationData? _dockedCitation;

  // Composer dock state.
  final TextEditingController _composerCtrl = TextEditingController();
  final FocusNode _composerFocus = FocusNode();
  bool _globalAskMode = false;
  LlmReasoningEffort? _dailyEffortOverride;
  LlmReasoningEffort? _dossierEffortOverride;
  LlmReasoningEffort? _composerEffortOverride;

  LlmReasoningEffort _effectiveDailyEffort(AppSettings settings) =>
      _dailyEffortOverride ?? settings.llmReasoningEffort;

  LlmReasoningEffort _effectiveDossierEffort(AppSettings settings) =>
      _dossierEffortOverride ?? settings.llmReasoningEffort;

  LlmReasoningEffort _effectiveComposerEffort(AppSettings settings) =>
      _composerEffortOverride ?? settings.llmReasoningEffort;

  Object? _localError;
  String? _concurrencyNotice;
  String? _toastNotice;
  String? _loadedDailyDate;

  StreamSubscription<List<LivingArtifact>>? _dossiersSub;
  IntelligenceHubKeyboardHandle? _hubHandle;

  String get _selectedDate {
    final stored = ref.read(selectedHubDateProvider);
    return _dates.contains(stored) ? stored : _dates.first;
  }

  bool get _isToday => _selectedDate == _dates.first;
  String get _siteId => ref.read(forumRepositoryProvider).siteId;

  String? get _selectedDossierId => ref.read(selectedHubDossierIdProvider);

  LivingArtifact? _resolveSelectedDossier(String? selectedId) {
    if (_dossiers.isEmpty) return null;
    if (selectedId != null) {
      final hit = _dossiers.where((d) => d.id == selectedId).firstOrNull;
      if (hit != null) return hit;
    }
    // If selectedId belongs to an active/interrupted creating dossier not yet
    // persisted, return null so the live/interrupted dossier card renders!
    if (selectedId != null && selectedId.startsWith('dossier:')) {
      final task = ref
          .read(aiTaskOrchestratorProvider)
          .taskById(AiTaskOrchestrator.dossierKey(selectedId));
      if (task != null &&
          (task.isRunning || task.isInterrupted || task.isFailed)) {
        return null;
      }
    }
    return _dossiers.first;
  }

  LivingArtifact? _activeArtifact(
    IntelligenceHubTab tab,
    String? selectedDossierId,
  ) => tab == IntelligenceHubTab.daily
      ? _dailyArtifact
      : _resolveSelectedDossier(selectedDossierId);

  @override
  void initState() {
    super.initState();
    _composerFocus.addListener(_onComposerFocusChanged);
    final handle = ref.read(intelligenceHubKeyboardHandleProvider);
    _hubHandle = handle;
    handle.handleEscape = _handleEscapeKey;
    handle.openAskOrNewSheet = () => unawaited(_openNewDossierOrAskSheet());

    final store = ref.read(livingArtifactStoreProvider);
    _dossiersSub = store
        .watchByKind(_siteId, LivingArtifactKind.dossier)
        .listen((list) {
          if (!mounted) return;
          setState(() {
            _dossiers = list;
          });
          if (_selectedDossierId == null && list.isNotEmpty) {
            ref.read(selectedHubDossierIdProvider.notifier).set(list.first.id);
          }
        });
    unawaited(_loadInitialData());
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncViewContext());
  }

  void _syncViewContext() {
    if (!mounted) return;
    final tab = ref.read(activeIntelligenceTabProvider);
    ref
        .read(aiTaskOrchestratorProvider.notifier)
        .updateActiveViewContext(
          AiActiveViewContext(
            navTab: 1,
            onThreadRoute: false,
            hubDateKey: _selectedDate,
            hubDossierId: _selectedDossierId,
            hubTabIsDossiers: tab == IntelligenceHubTab.dossiers,
          ),
        );
  }

  void _onComposerFocusChanged() {
    if (!mounted) return;
    // Hide the floating mobile bottom nav while the composer is focused so it
    // never sits on top of the composer dock or soft keyboard.
    ref.read(mobileChromeHiddenProvider.notifier).set(_composerFocus.hasFocus);
    setState(() {});
  }

  @override
  void dispose() {
    // NEVER cancel orchestrator AI tasks here — tasks outlive tab switches!
    _composerFocus.removeListener(_onComposerFocusChanged);
    unawaited(_dossiersSub?.cancel());
    _composerCtrl.dispose();
    _composerFocus.dispose();
    final handle = _hubHandle;
    if (handle != null && handle.handleEscape == _handleEscapeKey) {
      handle.handleEscape = null;
      handle.openAskOrNewSheet = null;
    }
    super.dispose();
  }

  /// Strict Esc peel-back order inside Intelligence Hub:
  /// docked evidence bar -> sources drawer -> bidirectional source focus -> unfocus.
  bool _handleEscapeKey() {
    if (_dockedCitation != null) {
      setState(() => _dockedCitation = null);
      return true;
    }
    if (_sourcesDrawerOpen) {
      setState(() => _sourcesDrawerOpen = false);
      return true;
    }
    if (_focusedSourceKey != null) {
      setState(() => _focusedSourceKey = null);
      return true;
    }
    return false;
  }

  Future<void> _loadInitialData() async {
    final repo = ref.read(forumRepositoryProvider);
    final store = ref.read(livingArtifactStoreProvider);
    final targetDate = _selectedDate;
    final footprintDates = <String>{};
    for (final d in _dates.skip(1)) {
      final reads = await repo.loadDailyReads(d);
      if (reads.isNotEmpty) footprintDates.add(d);
    }
    final daily = await store.loadDaily(_siteId, targetDate);
    final dossiers = await store.listByKind(
      _siteId,
      LivingArtifactKind.dossier,
    );
    if (!mounted) return;
    setState(() {
      _datesWithFootprint
        ..clear()
        ..addAll(footprintDates);
      _dailyArtifact = daily;
      _loadedDailyDate = targetDate;
      _dossiers = dossiers;
    });
    if (_selectedDossierId == null && dossiers.isNotEmpty) {
      ref.read(selectedHubDossierIdProvider.notifier).set(dossiers.first.id);
    }
    _syncViewContext();
  }

  Future<void> _loadDailyForDate(String dateKey) async {
    final store = ref.read(livingArtifactStoreProvider);
    final loaded = await store.loadDaily(_siteId, dateKey);
    if (!mounted || _selectedDate != dateKey) return;
    setState(() {
      _dailyArtifact = loaded;
      _loadedDailyDate = dateKey;
    });
  }

  Future<void> _selectDate(String dateKey) async {
    if (dateKey == _selectedDate) return;
    unawaited(HapticFeedback.selectionClick());
    ref.read(selectedHubDateProvider.notifier).set(dateKey);
    final store = ref.read(livingArtifactStoreProvider);
    final loaded = await store.loadDaily(_siteId, dateKey);
    if (!mounted) return;
    setState(() {
      _dailyArtifact = loaded;
      _loadedDailyDate = dateKey;
      _historicalTab = _HistoricalSubTab.timeline;
      _focusedSourceKey = null;
      _dockedCitation = null;
      _localError = null;
      _concurrencyNotice = null;
    });
    _syncViewContext();
  }

  Future<void> _selectDossierId(String dossierId) async {
    unawaited(HapticFeedback.selectionClick());
    ref.read(selectedHubDossierIdProvider.notifier).set(dossierId);
    setState(() {
      _focusedSourceKey = null;
      _dockedCitation = null;
      _localError = null;
      _concurrencyNotice = null;
    });
    _syncViewContext();
    final dossier = _dossiers.where((d) => d.id == dossierId).firstOrNull;
    if (dossier != null && dossier.unreadDeltaCount > 0) {
      await ref
          .read(livingArtifactStoreProvider)
          .clearUnreadDelta(_siteId, dossier.id);
    }
  }

  Future<void> _selectDossier(LivingArtifact dossier) =>
      _selectDossierId(dossier.id);

  void _handleStartResult(AiTaskStartResult result) {
    if (result.status == AiTaskStartStatus.concurrencyFull) {
      setState(() {
        _concurrencyNotice = result.message;
        _localError = null;
      });
    } else if (result.status == AiTaskStartStatus.unconfigured) {
      setState(() {
        _localError = result.message ?? '尚未配置 AI 模型密钥，请前往「设置 → AI 引擎」完成配置。';
        _concurrencyNotice = null;
      });
    } else {
      setState(() {
        _localError = null;
        _concurrencyNotice = null;
        _toastNotice = null;
      });
    }
  }

  Future<void> _triggerDailyRun() async {
    final targetDate = _selectedDate;
    final isToday = _isToday;
    final settings = ref.read(appSettingsProvider);
    final res = ref
        .read(aiTaskOrchestratorProvider.notifier)
        .startDailyRun(
          dateKey: targetDate,
          isToday: isToday,
          effort: _effectiveDailyEffort(settings),
          providerBuilder: widget.providerBuilder,
        );
    _handleStartResult(res);
  }

  Future<void> _triggerNewDossierResearch(
    NewDossierSheetRequest req, {
    String? existingId,
  }) async {
    if (req.isGlobalQuestion) {
      await _submitQuestion(
        req.brief,
        forceGlobal: true,
        effortOverride: req.reasoningEffort,
      );
      return;
    }
    ref
        .read(activeIntelligenceTabProvider.notifier)
        .set(IntelligenceHubTab.dossiers);
    final res = ref
        .read(aiTaskOrchestratorProvider.notifier)
        .startDossierResearch(
          title: req.title,
          brief: req.brief,
          pinned: req.pinned,
          boardScope: req.boardScope,
          existingId: existingId,
          effort: req.reasoningEffort,
          providerBuilder: widget.providerBuilder,
        );
    _handleStartResult(res);
    if (res.accepted && res.taskId != null) {
      ref.read(selectedHubDossierIdProvider.notifier).set(res.taskId);
      _syncViewContext();
    }
  }

  Future<void> _refreshSelectedDossier(LivingArtifact dossier) async {
    final settings = ref.read(appSettingsProvider);
    final res = ref
        .read(aiTaskOrchestratorProvider.notifier)
        .startDossierRefresh(
          dossier: dossier,
          effort: _effectiveDossierEffort(settings),
          providerBuilder: widget.providerBuilder,
        );
    _handleStartResult(res);
  }

  Future<void> _togglePinDossier(LivingArtifact dossier) async {
    final updated = dossier.copyWith(
      pinned: !dossier.pinned,
      updatedAtMs: DateTime.now().toUtc().millisecondsSinceEpoch,
    );
    await ref.read(livingArtifactStoreProvider).save(updated);
    unawaited(HapticFeedback.selectionClick());
  }

  Future<void> _exportArtifact(LivingArtifact artifact) async {
    final adapter = ref.read(forumAdapterProvider);
    final md = exportArtifactToMarkdown(artifact, adapter);
    await Clipboard.setData(ClipboardData(text: md));
    unawaited(HapticFeedback.lightImpact());
    if (!mounted) return;
    setState(() {
      _toastNotice = '已复制 Obsidian 兼容 Markdown（含 YAML Frontmatter 与 4D4Y 链接）';
    });
  }

  Future<void> _submitQuestion(
    String rawQuestion, {
    bool? forceGlobal,
    LlmReasoningEffort? effortOverride,
  }) async {
    final q = rawQuestion.trim();
    if (q.isEmpty) return;
    _composerCtrl.clear();
    final settings = ref.read(appSettingsProvider);
    final tab = ref.read(activeIntelligenceTabProvider);
    final current = _activeArtifact(tab, _selectedDossierId);
    final useGlobal = forceGlobal ?? (_globalAskMode || current == null);
    final res = ref
        .read(aiTaskOrchestratorProvider.notifier)
        .startHubQuestion(
          question: q,
          targetArtifact: current,
          forceGlobal: useGlobal,
          currentDateKey: _selectedDate,
          effort: effortOverride ?? _effectiveComposerEffort(settings),
          providerBuilder: widget.providerBuilder,
        );
    _handleStartResult(res);
  }

  Future<void> _promoteTurnToDossier(
    ArtifactQaTurn turn,
    List<ArtifactSourceEntry> sources,
  ) async {
    final store = ref.read(livingArtifactStoreProvider);
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final sections = ForumResearchAgent.parseDossierSections(turn.answerMd);
    final dossier = LivingArtifact(
      siteId: _siteId,
      id: 'dossier:$nowMs',
      kind: LivingArtifactKind.dossier,
      title: turn.question.length > 20
          ? '${turn.question.substring(0, 20)}…'
          : turn.question,
      brief: turn.question,
      watermarkMs: nowMs,
      payload: LivingArtifactPayload(
        summaryMd: sections.core,
        consensusMd: sections.consensus,
        minorityMd: sections.minority,
        sources: sources,
        steps: turn.steps,
        elapsedMs: turn.elapsedMs,
        auditSummary: turn.auditSummary,
        model: turn.model,
      ),
      qaTurns: <ArtifactQaTurn>[turn],
      createdAtMs: nowMs,
      updatedAtMs: nowMs,
    );
    await store.save(dossier);
    if (!mounted) return;
    ref
        .read(activeIntelligenceTabProvider.notifier)
        .set(IntelligenceHubTab.dossiers);
    ref.read(selectedHubDossierIdProvider.notifier).set(dossier.id);
    setState(() {
      _toastNotice = '已升格为专题档案，完整保留正文、来源与轨迹';
    });
    _syncViewContext();
  }

  Future<void> _openNewDossierOrAskSheet({
    String initialTitle = '',
    String initialBrief = '',
    bool startAsGlobalQuestion = false,
  }) async {
    final settings = ref.read(appSettingsProvider);
    final repo = ref.read(forumRepositoryProvider);
    final cached = await repo.loadRecentCachedThreads(limit: 12);
    final ideas = <String>[
      for (final t in cached.take(3)) '调研「${t.title}」相关的社区真实口碑与最新进展',
    ];
    if (!mounted) return;
    final req = await showNewDossierResearchSheet(
      context,
      catalog: repo.catalog,
      initialReasoningEffort: startAsGlobalQuestion
          ? _effectiveComposerEffort(settings)
          : _effectiveDossierEffort(settings),
      inspirationPrompts: ideas,
      initialTitle: initialTitle,
      initialBrief: initialBrief,
      startAsGlobalQuestion: startAsGlobalQuestion,
    );
    if (req == null || !mounted) return;
    await _triggerNewDossierResearch(req);
  }

  void _openThreadById(
    String threadId, {
    String? title,
    String? boardId,
    String? postId,
  }) {
    final locator = postId != null && postId.isNotEmpty
        ? ContainingPost(postId)
        : threadTitleLocator(ref, null);
    widget.onOpenThread(
      ThreadSelection(
        threadId: threadId,
        locator: locator,
        initialTitle: title,
        boardId: boardId,
      ),
    );
  }

  void _openSource(ArtifactSourceEntry src) {
    if (src.origin == ArtifactSourceOrigin.web &&
        src.url != null &&
        src.url!.isNotEmpty) {
      unawaited(
        handleForumOrExternalUrl(
          context,
          ref,
          src.url!,
          mode: ForumLinkOpenMode.peek,
          onOpenThreadOverride: widget.onOpenThread,
          sourceLabel: '情报来源',
        ),
      );
      return;
    }
    if (src.threadId != null && src.threadId!.isNotEmpty) {
      _openThreadById(
        src.threadId!,
        title: src.title,
        boardId: src.boardId,
        postId: src.postId,
      );
    }
  }

  EditorialCitationData _citationDataForSource(ArtifactSourceEntry src) {
    final isWeb = src.origin == ArtifactSourceOrigin.web;
    final forumTarget = (isWeb && src.url != null && src.url!.isNotEmpty)
        ? resolveActiveForumLink(ref, src.url!)
        : null;
    final isInApp = !isWeb || forumTarget != null;
    return EditorialCitationData(
      key: src.key,
      voice: isInApp
          ? EditorialCitationVoice.thread
          : EditorialCitationVoice.web,
      code: isWeb ? (forumTarget != null ? '¶' : '↗') : '¶ ${src.key}',
      contextLabel: src.title.length > 12
          ? '${src.title.substring(0, 11)}…'
          : src.title,
      title: src.title,
      excerpt: src.excerpt,
      meta: src.meta.isNotEmpty ? src.meta : (src.url ?? ''),
      primaryActionLabel: !isWeb
          ? '定位原帖 ↗'
          : (forumTarget != null ? '应用内速览' : '浏览器打开 ↗'),
      onPrimaryAction: () => _openSource(src),
    );
  }

  Map<String, EditorialCitationData> _citationsMapFor(
    LivingArtifact? artifact,
  ) {
    if (artifact == null) return const <String, EditorialCitationData>{};
    final map = <String, EditorialCitationData>{};
    for (final src in artifact.payload.sources) {
      if (src.key.isEmpty) continue;
      map[src.key] = _citationDataForSource(src);
    }
    return map;
  }

  bool _matchesFocus(Iterable<String> keys, String rawText) {
    final focus = _focusedSourceKey;
    if (focus == null || focus.isEmpty) return true;
    if (keys.contains(focus)) return true;
    return rawText.contains('[$focus]') || rawText.contains(focus);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final tab = ref.watch(activeIntelligenceTabProvider);
    final selectedDateRaw = ref.watch(selectedHubDateProvider);
    final selectedDate = _dates.contains(selectedDateRaw)
        ? selectedDateRaw
        : _dates.first;
    final selectedDossierId = ref.watch(selectedHubDossierIdProvider);
    final settings = ref.watch(appSettingsProvider);
    final orchestratorState = ref.watch(aiTaskOrchestratorProvider);
    final orchestrator = ref.read(aiTaskOrchestratorProvider.notifier);

    // Schedule daily load only when date changes AND not already in-flight.
    if (_loadedDailyDate != selectedDate) {
      _loadedDailyDate = selectedDate;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_loadDailyForDate(selectedDate));
      });
    }

    // Listen for completed daily / QA tasks so local _dailyArtifact refreshes seamlessly.
    ref.listen<AiOrchestratorState>(aiTaskOrchestratorProvider, (prev, next) {
      final dailyTask = next.taskById(
        AiTaskOrchestrator.dailyKey(selectedDate),
      );
      final prevDaily = prev?.taskById(
        AiTaskOrchestrator.dailyKey(selectedDate),
      );
      if (dailyTask != null &&
          dailyTask.isCompleted &&
          dailyTask.resultArtifact != null &&
          (dailyTask.updatedAtMs != prevDaily?.updatedAtMs ||
              prevDaily?.status != AiTaskStatus.completed)) {
        if (mounted) {
          setState(() => _dailyArtifact = dailyTask.resultArtifact);
        }
      }
      final gqa = next.taskById(AiTaskOrchestrator.globalQaKey);
      final prevGqa = prev?.taskById(AiTaskOrchestrator.globalQaKey);
      if (gqa != null &&
          gqa.isCompleted &&
          gqa.resultArtifact != null &&
          (gqa.updatedAtMs != prevGqa?.updatedAtMs ||
              prevGqa?.status != AiTaskStatus.completed)) {
        final art = gqa.resultArtifact!;
        if (mounted) {
          if (art.kind == LivingArtifactKind.daily &&
              art.dateKey == selectedDate) {
            setState(() => _dailyArtifact = art);
          } else if (art.kind == LivingArtifactKind.dossier) {
            ref.read(selectedHubDossierIdProvider.notifier).set(art.id);
          } else if (art.kind == LivingArtifactKind.adHocQa &&
              _dailyArtifact == null) {
            setState(() => _dailyArtifact = art);
          }
        }
      }
      final currentArt = _activeArtifact(tab, selectedDossierId);
      if (currentArt != null) {
        final aqa = next.taskById(
          AiTaskOrchestrator.artifactQaKey(currentArt.id),
        );
        final prevAqa = prev?.taskById(
          AiTaskOrchestrator.artifactQaKey(currentArt.id),
        );
        if (aqa != null &&
            aqa.isCompleted &&
            aqa.resultArtifact != null &&
            (aqa.updatedAtMs != prevAqa?.updatedAtMs ||
                prevAqa?.status != AiTaskStatus.completed)) {
          if (mounted && aqa.resultArtifact!.kind == LivingArtifactKind.daily) {
            setState(() => _dailyArtifact = aqa.resultArtifact);
          }
        }
      }
    });

    final activeArtifact = _activeArtifact(tab, selectedDossierId);
    final dailyTask = orchestratorState.taskById(
      AiTaskOrchestrator.dailyKey(selectedDate),
    );
    final creatingDossierTasks =
        orchestratorState.tasks.values
            .where(
              (t) =>
                  (t.isRunning || t.isInterrupted) &&
                  t.kind == AiTaskKind.dossierCreate &&
                  !_dossiers.any((d) => d.id == t.targetRoute.dossierId),
            )
            .toList()
          ..sort((a, b) => b.startedAtMs.compareTo(a.startedAtMs));

    final selectedDossierTask = () {
      if (selectedDossierId != null) {
        final hit = orchestratorState.taskById(
          AiTaskOrchestrator.dossierKey(selectedDossierId),
        );
        if (hit != null) return hit;
      }
      if (activeArtifact != null &&
          activeArtifact.kind == LivingArtifactKind.dossier) {
        return orchestratorState.taskById(
          AiTaskOrchestrator.dossierKey(activeArtifact.id),
        );
      }
      return creatingDossierTasks.firstOrNull;
    }();

    final qaTask = () {
      if (activeArtifact != null) {
        final artQa = orchestratorState.taskById(
          AiTaskOrchestrator.artifactQaKey(activeArtifact.id),
        );
        if (artQa != null && (artQa.isRunning || artQa.isFailed)) return artQa;
      }
      final gqa = orchestratorState.taskById(AiTaskOrchestrator.globalQaKey);
      if (gqa != null && (gqa.isRunning || gqa.isFailed)) return gqa;
      return null;
    }();

    final visibleRunningTask = tab == IntelligenceHubTab.daily
        ? ((dailyTask?.isRunning ?? false)
              ? dailyTask
              : ((qaTask?.isRunning ?? false) ? qaTask : null))
        : ((selectedDossierTask?.isRunning ?? false)
              ? selectedDossierTask
              : ((qaTask?.isRunning ?? false) ? qaTask : null));

    final hairlinePhase = visibleRunningTask != null
        ? mapAiRunPhase(visibleRunningTask.ledger?.phase ?? AiRunPhase.tooling)
        : EditorialAiProgressPhase.idle;

    final activeError =
        _localError ??
        (tab == IntelligenceHubTab.daily
            ? (dailyTask?.isFailed == true
                  ? dailyTask!.error
                  : (qaTask?.isFailed == true ? qaTask!.error : null))
            : (selectedDossierTask?.isFailed == true
                  ? selectedDossierTask!.error
                  : (qaTask?.isFailed == true ? qaTask!.error : null)));

    final sources =
        activeArtifact?.payload.sources ?? const <ArtifactSourceEntry>[];
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= DejavuThemeTokens.mediumBreakpoint;

    final focusedSource = _focusedSourceKey == null
        ? null
        : sources.where((s) => s.key == _focusedSourceKey).firstOrNull;

    return ColoredBox(
      color: tokens.bgCanvas,
      child: Column(
        children: <Widget>[
          _buildTopMasthead(
            context,
            tokens: tokens,
            type: type,
            tab: tab,
            sourceCount: sources.length,
            isWide: isWide,
            sources: sources,
            hairlinePhase: hairlinePhase,
            orchestratorState: orchestratorState,
            creatingDossierCount: creatingDossierTasks.length,
          ),
          if (tab == IntelligenceHubTab.daily)
            _buildDateRuler(tokens, type, selectedDate: selectedDate),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (tab == IntelligenceHubTab.dossiers && isWide)
                  _buildDossierDirectoryRail(
                    tokens,
                    type,
                    selectedDossierId:
                        selectedDossierId ??
                        activeArtifact?.id ??
                        creatingDossierTasks.firstOrNull?.targetRoute.dossierId,
                    creatingDossierTasks: creatingDossierTasks,
                    orchestratorState: orchestratorState,
                  ),
                Expanded(
                  child: Column(
                    children: <Widget>[
                      Expanded(
                        child: tab == IntelligenceHubTab.daily
                            ? _buildDailyBody(
                                context,
                                tokens: tokens,
                                type: type,
                                settings: settings,
                                selectedDate: selectedDate,
                                dailyTask: dailyTask,
                                qaTask: qaTask,
                                activeError: activeError,
                                focusedSource: focusedSource,
                                citationsMap: _citationsMapFor(activeArtifact),
                              )
                            : _buildDossierBody(
                                context,
                                tokens: tokens,
                                type: type,
                                settings: settings,
                                isWide: isWide,
                                dossier: _resolveSelectedDossier(
                                  selectedDossierId,
                                ),
                                selectedDossierId: selectedDossierId,
                                selectedDossierTask: selectedDossierTask,
                                creatingDossierTasks: creatingDossierTasks,
                                qaTask: qaTask,
                                activeError: activeError,
                                focusedSource: focusedSource,
                                citationsMap: _citationsMapFor(activeArtifact),
                              ),
                      ),
                      if (_dockedCitation != null)
                        DockedEvidenceBar(
                          citation: _dockedCitation!,
                          onClose: () => setState(() => _dockedCitation = null),
                        ),
                      IntelligenceComposerDock(
                        controller: _composerCtrl,
                        focusNode: _composerFocus,
                        globalAskMode: _globalAskMode,
                        canAskCurrent: activeArtifact != null,
                        reserveMobileNavClearance:
                            !isWide &&
                            !_composerFocus.hasFocus &&
                            MediaQuery.viewInsetsOf(context).bottom == 0,
                        onToggleGlobalMode: (v) =>
                            setState(() => _globalAskMode = v),
                        reasoningEffort: _effectiveComposerEffort(settings),
                        isEffortLocalOverride: _composerEffortOverride != null,
                        onReasoningEffortChanged: (effort) => setState(
                          () => _composerEffortOverride =
                              effort == settings.llmReasoningEffort
                              ? null
                              : effort,
                        ),
                        isRunning: qaTask?.isRunning ?? false,
                        suggestedFollowups:
                            activeArtifact?.payload.suggestedFollowups ??
                            const <String>[],
                        onTapFollowup: (q) => unawaited(_submitQuestion(q)),
                        onSubmit: () =>
                            unawaited(_submitQuestion(_composerCtrl.text)),
                        onStop: () {
                          if (qaTask != null) orchestrator.cancel(qaTask.id);
                        },
                      ),
                    ],
                  ),
                ),
                if (isWide && _sourcesDrawerOpen)
                  IntelligenceSourcesDrawer(
                    sources: sources,
                    focusedSourceKey: _focusedSourceKey,
                    onToggleFocus: _toggleFocusSource,
                    onOpenSource: _openSource,
                    onClose: () => setState(() => _sourcesDrawerOpen = false),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  bool _hasExternalOrMultiTasks(AiOrchestratorState orchestratorState) {
    if (orchestratorState.activeCount >= 2 ||
        orchestratorState.interruptedTasks.isNotEmpty) {
      return true;
    }
    return orchestratorState.runningTasks.any((t) => t.kind.isThreadTask) ||
        orchestratorState.unreadCompletedTasks.any((t) => t.kind.isThreadTask);
  }

  Widget _buildMobileHubQueueChip(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    AiOrchestratorState orchestratorState,
  ) {
    final running = orchestratorState.activeCount;
    final unread = orchestratorState.unreadCompletedTasks.length;
    final isRunning = running > 0;
    final fg = isRunning ? tokens.accentAi : tokens.semanticPositive;
    final label = isRunning
        ? '队列 $running/${orchestratorState.maxConcurrency}'
        : '已成稿 $unread';
    return InkWell(
      key: const Key('hub_queue_btn'),
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
      onTap: () {
        unawaited(HapticFeedback.selectionClick());
        ref.read(aiTaskNavigationHandleProvider).openQueueSheet?.call();
      },
      child: Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          color: tokens.softTint(fg),
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
          border: Border.all(color: tokens.softBorder(fg)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (isRunning)
              AiStatusBreathingDot(running: true, size: 5.5, color: fg)
            else
              Icon(FLucideIcons.check, size: 11.5, color: fg),
            const SizedBox(width: 5),
            Text(
              label,
              style: type.metaMono.copyWith(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _toggleFocusSource(String key) {
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _focusedSourceKey = _focusedSourceKey == key ? null : key;
    });
  }

  Widget _buildTopMasthead(
    BuildContext context, {
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required IntelligenceHubTab tab,
    required int sourceCount,
    required bool isWide,
    required List<ArtifactSourceEntry> sources,
    required EditorialAiProgressPhase hairlinePhase,
    required AiOrchestratorState orchestratorState,
    required int creatingDossierCount,
  }) {
    final hasFocus = _focusedSourceKey != null;
    final showDailyDot =
        tab != IntelligenceHubTab.daily &&
        (orchestratorState.hasRunningDaily || orchestratorState.hasUnreadDaily);
    final dailyDotRunning = orchestratorState.hasRunningDaily;
    final showDossierDot =
        tab != IntelligenceHubTab.dossiers &&
        (orchestratorState.hasRunningDossier ||
            orchestratorState.hasUnreadDossier);
    final dossierDotRunning = orchestratorState.hasRunningDossier;

    return SafeArea(
      bottom: false,
      child: Stack(
        children: <Widget>[
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            decoration: BoxDecoration(
              color: tokens.bgSurface,
              border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
            ),
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Wrap(
                    spacing: 10,
                    runSpacing: 6,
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
                            'AI 情报',
                            style: type.sectionHeading.copyWith(fontSize: 15.5),
                          ),
                        ],
                      ),
                      _TwoCorePillSwitch(
                        active: tab,
                        dossierCount: _dossiers.length + creatingDossierCount,
                        showDailyDot: showDailyDot,
                        dailyDotRunning: dailyDotRunning,
                        showDossierDot: showDossierDot,
                        dossierDotRunning: dossierDotRunning,
                        onChange: (next) {
                          if (next == tab) return;
                          unawaited(HapticFeedback.selectionClick());
                          setState(() {
                            _focusedSourceKey = null;
                            _dockedCitation = null;
                            _localError = null;
                            _concurrencyNotice = null;
                          });
                          ref
                              .read(activeIntelligenceTabProvider.notifier)
                              .set(next);
                          WidgetsBinding.instance.addPostFrameCallback(
                            (_) => _syncViewContext(),
                          );
                        },
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      EditorialButton(
                        key: const Key('hub_ask_or_new_btn'),
                        label: '问社区 / 建专题',
                        icon: FLucideIcons.plus,
                        compact: true,
                        variant: EditorialButtonVariant.subtle,
                        onPressed: () => unawaited(_openNewDossierOrAskSheet()),
                      ),
                      EditorialButton(
                        key: const Key('hub_sources_toggle_btn'),
                        label: hasFocus
                            ? '来源 ($sourceCount) · 已聚焦'
                            : '来源 ($sourceCount)',
                        icon: FLucideIcons.bookOpen,
                        compact: true,
                        variant: (_sourcesDrawerOpen || hasFocus)
                            ? EditorialButtonVariant.ai
                            : EditorialButtonVariant.subtle,
                        onPressed: () {
                          if (isWide) {
                            setState(
                              () => _sourcesDrawerOpen = !_sourcesDrawerOpen,
                            );
                          } else {
                            unawaited(
                              showEditorialAdaptiveSheet<void>(
                                context: context,
                                builder: (ctx, _) => IntelligenceSourcesDrawer(
                                  sources: sources,
                                  focusedSourceKey: _focusedSourceKey,
                                  onToggleFocus: (k) {
                                    _toggleFocusSource(k);
                                    Navigator.of(ctx).pop();
                                  },
                                  onOpenSource: (s) {
                                    Navigator.of(ctx).pop();
                                    _openSource(s);
                                  },
                                  onClose: () => Navigator.of(ctx).pop(),
                                  isSheet: true,
                                ),
                              ),
                            );
                          }
                        },
                      ),
                      if (!isWide &&
                          _hasExternalOrMultiTasks(orchestratorState))
                        _buildMobileHubQueueChip(
                          tokens,
                          type,
                          orchestratorState,
                        ),
                      if (!isWide)
                        EditorialSearchAnchorButton(
                          buttonKey: const Key('hub_search_anchor_btn'),
                          tooltip: '统一搜索',
                          onPressed: () => ref
                              .read(globalSearchLauncherProvider)
                              .openSearch
                              ?.call(),
                        ),
                    ],
                  ),
                ],
              ),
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
              ? '今日 · 增量'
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
                  if (isToday) ...<Widget>[
                    Container(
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

  Widget _buildDailyBody(
    BuildContext context, {
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required AppSettings settings,
    required String selectedDate,
    required AiManagedTask? dailyTask,
    required AiManagedTask? qaTask,
    required Object? activeError,
    required ArtifactSourceEntry? focusedSource,
    required Map<String, EditorialCitationData> citationsMap,
  }) {
    final isToday = selectedDate == _dates.first;
    final dailyRunning = dailyTask?.isRunning ?? false;
    final artifact = _dailyArtifact;
    final entries =
        artifact?.payload.timelineEntries ?? const <TimelineDeltaEntry>[];
    final recap = artifact?.payload.recap;
    final hasFootprint =
        !isToday &&
        (_datesWithFootprint.contains(selectedDate) || recap != null);
    final pinnedWithDelta = _dossiers.where((d) => d.pinned).toList();

    final watermarkTime = artifact != null && artifact.watermarkMs > 0
        ? _formatHm(
            DateTime.fromMillisecondsSinceEpoch(
              artifact.watermarkMs,
              isUtc: true,
            ).toLocal(),
          )
        : '尚未同步';

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: DejavuThemeTokens.maxReadingWidth,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (_concurrencyNotice != null) ...<Widget>[
                AiConcurrencyLimitBanner(
                  message: _concurrencyNotice!,
                  onDismiss: () => setState(() => _concurrencyNotice = null),
                  onManageQueue: () => ref
                      .read(aiTaskNavigationHandleProvider)
                      .openQueueSheet
                      ?.call(),
                ),
                const SizedBox(height: 12),
              ],
              if (_toastNotice != null) ...<Widget>[
                EditorialStatusBanner(
                  message: _toastNotice!,
                  tone: EditorialBannerTone.ai,
                  actionLabel: '知道了',
                  onAction: () => setState(() => _toastNotice = null),
                ),
                const SizedBox(height: 12),
              ],
              if (dailyTask != null && dailyTask.isInterrupted) ...<Widget>[
                _buildInterruptedTaskBanner(dailyTask),
                const SizedBox(height: 12),
              ],
              if (activeError != null) ...<Widget>[
                _buildErrorBanner(tokens, type, activeError),
                const SizedBox(height: 12),
              ],
              if (focusedSource != null) ...<Widget>[
                SourceFocusBanner(
                  source: focusedSource,
                  onPreview: () => setState(
                    () =>
                        _dockedCitation = _citationDataForSource(focusedSource),
                  ),
                  onClear: () => setState(() => _focusedSourceKey = null),
                ),
                const SizedBox(height: 12),
              ],
              // Masthead for Daily Chronicle
              Wrap(
                spacing: 12,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        isToday
                            ? 'TODAY LIVE CHRONICLE'
                            : 'HISTORICAL CHRONICLE · $selectedDate',
                        style: type.microCaps.copyWith(color: tokens.accentAi),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        isToday ? '今日活版时间轴' : '$selectedDate 社区日报',
                        style: type.masthead.copyWith(fontSize: 22),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      if (artifact != null)
                        EditorialButton(
                          key: const Key('daily_export_md_btn'),
                          label: '导出 .md',
                          icon: FLucideIcons.download,
                          compact: true,
                          variant: EditorialButtonVariant.subtle,
                          onPressed: () => unawaited(_exportArtifact(artifact)),
                        ),
                      AiEffortSplitActionButton(
                        selected: _effectiveDailyEffort(settings),
                        isLocalOverride: _dailyEffortOverride != null,
                        effortKey: const Key('hub_daily_effort_selector'),
                        actionKey: const Key('daily_check_delta_btn'),
                        label: isToday
                            ? '检查此刻新增量'
                            : (artifact == null ? '生成该日日报' : '重新编撰'),
                        icon: isToday || artifact == null
                            ? FLucideIcons.sparkles
                            : FLucideIcons.refreshCw,
                        compact: true,
                        variant: EditorialButtonVariant.ai,
                        effortEnabled: !dailyRunning,
                        actionEnabled: !dailyRunning,
                        onEffortChanged: (effort) => setState(
                          () => _dailyEffortOverride =
                              effort == settings.llmReasoningEffort
                              ? null
                              : effort,
                        ),
                        onPressed: dailyRunning
                            ? null
                            : () => unawaited(_triggerDailyRun()),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              EditorialDatelineRule(
                leading: isToday ? '最新水位 $watermarkTime' : '归档刊期 $selectedDate',
                trailing: '累计 ${entries.length} 期增量',
              ),
              // Historical underline sub-tab bar (ONLY when date has footprint!)
              if (hasFootprint) ...<Widget>[
                const SizedBox(height: 10),
                _HistoricalUnderlineRibbon(
                  active: _historicalTab,
                  readCount: recap?.readCount ?? 0,
                  followupCount: recap?.followups.length ?? 0,
                  onSelect: (next) => setState(() => _historicalTab = next),
                ),
              ],
              const SizedBox(height: 16),

              if (hasFootprint && _historicalTab == _HistoricalSubTab.recap)
                _buildPersonalRecapView(
                  tokens: tokens,
                  type: type,
                  recap: recap,
                  citationsMap: citationsMap,
                )
              else
                _buildLiveTimelineView(
                  tokens: tokens,
                  type: type,
                  isToday: isToday,
                  dailyTask: dailyTask,
                  entries: entries,
                  citationsMap: citationsMap,
                  watermarkTime: watermarkTime,
                ),

              // Today bottom exclusive Pinned Dossiers section
              if (isToday && pinnedWithDelta.isNotEmpty) ...<Widget>[
                const SizedBox(height: 22),
                _buildPinnedTrackersShelf(
                  tokens: tokens,
                  type: type,
                  pinnedDossiers: pinnedWithDelta,
                ),
              ],

              // Artifact grounded Q&A turns
              if (artifact != null && artifact.qaTurns.isNotEmpty) ...<Widget>[
                const SizedBox(height: 22),
                _buildQaTurnsSection(
                  tokens: tokens,
                  type: type,
                  artifact: artifact,
                  citationsMap: citationsMap,
                ),
              ],
              if (qaTask != null && qaTask.isRunning) ...<Widget>[
                const SizedBox(height: 18),
                _buildRunningQaPlaceholder(tokens, type, qaTask),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInterruptedTaskBanner(AiManagedTask task) {
    final orchestrator = ref.read(aiTaskOrchestratorProvider.notifier);
    return DejavuSurface(
      key: Key('interrupted_task_banner_${task.id}'),
      color: DejavuThemeTokens.of(context).semanticDangerSoft,
      borderColor: DejavuThemeTokens.of(context).semanticDangerBorder,
      padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          Text(
            '${task.title} · ${task.currentStepHeadline}',
            style: DejavuTypography.of(context).uiLabel.copyWith(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: DejavuThemeTokens.of(context).inkPrimary,
            ),
          ),
          Wrap(
            spacing: 6,
            children: <Widget>[
              EditorialButton(
                label: '一键重跑',
                icon: FLucideIcons.refreshCw,
                compact: true,
                variant: EditorialButtonVariant.ai,
                onPressed: () => unawaited(() async {
                  final res = await orchestrator.replayInterruptedTask(
                    task.id,
                    providerBuilder: widget.providerBuilder,
                  );
                  if (mounted) _handleStartResult(res);
                }()),
              ),
              EditorialButton(
                label: '丢弃',
                compact: true,
                variant: EditorialButtonVariant.subtle,
                onPressed: () => orchestrator.dismissTask(task.id),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRunningQaPlaceholder(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    AiManagedTask qaTask,
  ) {
    final snap = qaTask.ledger;
    final orchestrator = ref.read(aiTaskOrchestratorProvider.notifier);
    final buffer = orchestrator.streamBufferFor(qaTask.id);
    return Container(
      key: const Key('qa_running_placeholder'),
      padding: const EdgeInsets.only(left: 12),
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(color: tokens.accentAiBorder, width: 2),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (snap != null)
            EditorialLiveStepLedger(
              phase: mapAiRunPhase(snap.phase),
              headline: snap.headline ?? '正在检索论坛与核验回答…',
              steps: mapAiStepEntries(snap.steps),
              elapsedMs: qaTask.liveElapsedMs(
                DateTime.now().toUtc().millisecondsSinceEpoch,
              ),
              effortLabel: snap.effortLabel,
              onStop: () => orchestrator.cancel(qaTask.id),
              onSkipTool: (tool) =>
                  orchestrator.requestSkipTool(qaTask.id, tool),
            ),
          if (buffer != null)
            StreamingAiMarkdown(
              buffer: buffer,
              placeholder: const SizedBox.shrink(),
            )
          else if (qaTask.streamedText.isNotEmpty)
            AiEditorialMarkdownView(
              markdown: qaTask.streamedText,
              isStreaming: true,
            ),
        ],
      ),
    );
  }

  Widget _buildLiveTimelineView({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required bool isToday,
    required AiManagedTask? dailyTask,
    required List<TimelineDeltaEntry> entries,
    required Map<String, EditorialCitationData> citationsMap,
    required String watermarkTime,
  }) {
    final showRunningNode = dailyTask?.isRunning ?? false;
    if (!showRunningNode && entries.isEmpty) {
      return DejavuSurface(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              isToday ? '今日尚无增量节点' : '该日尚未生成归档时间轴',
              style: type.sectionHeading.copyWith(fontSize: 16),
            ),
            const SizedBox(height: 6),
            Text(
              '点击上方「${isToday ? '✦ 检查此刻新增量' : '✦ 生成该日日报'}」，AI 将自动比对版块增量与热帖动态，在本地持久化可独立复查轨迹的活版时间轴。',
              style: type.quoteBody.copyWith(color: tokens.inkSecondary),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (showRunningNode && dailyTask != null)
          _buildRunningTimelinePlaceholder(tokens, type, dailyTask),
        for (var i = 0; i < entries.length; i++)
          _TimelineDeltaNodeCard(
            entry: entries[i],
            isLatest: i == 0 && !showRunningNode,
            isLast: i == entries.length - 1,
            ledgerExpanded: _nodeLedgerExpanded[entries[i].id] ?? false,
            onToggleLedger: () => setState(() {
              _nodeLedgerExpanded[entries[i].id] =
                  !(_nodeLedgerExpanded[entries[i].id] ?? false);
            }),
            focusedSourceKey: _focusedSourceKey,
            matchesFocus: _matchesFocus,
            citationsMap: citationsMap,
            catalog: ref.read(boardCatalogProvider),
            showDebugShortcut: ref.watch(debugVisibleProvider),
            onInspectRun: () => unawaited(
              showAiRunTraceInspectorSheet(
                context,
                debugHub: ref.read(appDependenciesProvider).debugHub,
                runId: entries[i].runId,
                featureFilter: 'dailyChronicle',
              ),
            ),
            onOpenCatalogThread: (item) => _openThreadById(
              item.threadId,
              title: item.title,
              boardId: item.boardId,
            ),
            onSelectCitation: (c) => setState(() => _dockedCitation = c),
            onPromoteTopic: (hint) => unawaited(
              _openNewDossierOrAskSheet(
                initialTitle: hint,
                initialBrief: '深挖社区关于「$hint」的前因后果、主流观点与反方亲历。',
              ),
            ),
          ),
        if (entries.isNotEmpty) ...<Widget>[
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              Expanded(child: Divider(color: tokens.borderSubtle)),
              Flexible(
                flex: 6,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text(
                    '— 截至 $watermarkTime 已追平今日全部高信噪比增量 —',
                    textAlign: TextAlign.center,
                    style: type.metaMono.copyWith(
                      fontSize: 11,
                      color: tokens.inkMuted,
                    ),
                  ),
                ),
              ),
              Expanded(child: Divider(color: tokens.borderSubtle)),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildRunningTimelinePlaceholder(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    AiManagedTask dailyTask,
  ) {
    final snap = dailyTask.ledger;
    final orchestrator = ref.read(aiTaskOrchestratorProvider.notifier);
    final buffer = orchestrator.streamBufferFor(dailyTask.id);
    return Stack(
      key: const Key('timeline_running_node'),
      children: <Widget>[
        Positioned(
          left: 8.5,
          top: 15,
          bottom: 0,
          child: Container(width: 1, color: tokens.borderStrong),
        ),
        Positioned(
          left: 4,
          top: 5,
          child: Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: tokens.accentAi,
              shape: BoxShape.circle,
              border: Border.all(color: tokens.accentAiSoft, width: 3),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(26, 0, 0, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (snap != null)
                EditorialLiveStepLedger(
                  phase: mapAiRunPhase(snap.phase),
                  headline: snap.headline ?? '正在采集此刻新增量…',
                  steps: mapAiStepEntries(snap.steps),
                  elapsedMs: dailyTask.liveElapsedMs(
                    DateTime.now().toUtc().millisecondsSinceEpoch,
                  ),
                  effortLabel: snap.effortLabel,
                  onStop: () => orchestrator.cancel(dailyTask.id),
                  onSkipTool: (tool) =>
                      orchestrator.requestSkipTool(dailyTask.id, tool),
                )
              else
                EditorialLiveStepLedger(
                  phase: EditorialAiProgressPhase.tooling,
                  headline: dailyTask.currentStepHeadline,
                  steps: const <EditorialLiveStep>[],
                  elapsedMs: dailyTask.liveElapsedMs(
                    DateTime.now().toUtc().millisecondsSinceEpoch,
                  ),
                  onStop: () => orchestrator.cancel(dailyTask.id),
                ),
              if (buffer != null)
                StreamingAiMarkdown(
                  buffer: buffer,
                  placeholder: const SizedBox.shrink(),
                )
              else if (dailyTask.streamedText.isNotEmpty)
                AiEditorialMarkdownView(
                  markdown: dailyTask.streamedText,
                  isStreaming: true,
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPersonalRecapView({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required PersonalRecapPayload? recap,
    required Map<String, EditorialCitationData> citationsMap,
  }) {
    if (recap == null) {
      return DejavuSurface(
        padding: const EdgeInsets.all(18),
        child: Text(
          '该日存在本地阅读足迹。点击上方「生成该日日报」即可生成个人脉络复盘、已读剧情续报与未读遗珠精选。',
          style: type.quoteBody.copyWith(color: tokens.inkSecondary),
        ),
      );
    }

    final totalBoards = recap.boardDistribution.values.fold<int>(
      0,
      (a, b) => a + b,
    );
    final boardColors = <Color>[
      tokens.accentPrimary,
      tokens.accentAi,
      tokens.semanticPositive,
      tokens.inkMuted,
    ];

    return Column(
      key: const Key('personal_recap_view'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Optional collapsible recap trajectory
        if (recap.steps.isNotEmpty) ...<Widget>[
          Align(
            alignment: Alignment.centerRight,
            child: _TrajectoryToggleChip(
              key: const Key('recap_trajectory_toggle'),
              stepCount: recap.steps.length,
              elapsedMs: recap.elapsedMs,
              expanded: _recapLedgerExpanded,
              onTap: () =>
                  setState(() => _recapLedgerExpanded = !_recapLedgerExpanded),
            ),
          ),
          if (_recapLedgerExpanded) ...<Widget>[
            const SizedBox(height: 8),
            EditorialLiveStepLedger(
              phase: EditorialAiProgressPhase.completed,
              headline: recap.auditSummary,
              receiptSummary: recap.auditSummary,
              steps: mapAiStepEntries(recap.steps),
              elapsedMs: recap.elapsedMs,
              initiallyExpanded: true,
            ),
          ],
          const SizedBox(height: 10),
        ],
        // 1. Single-line typographic reading imprint strip
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: tokens.bgSurface,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            border: Border.all(color: tokens.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Wrap(
                spacing: 10,
                runSpacing: 4,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Text(
                    '阅读印记 · ${recap.readCount} 篇 · ${(recap.activeSeconds / 60).round()} 分钟',
                    style: type.metaMono.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: tokens.inkPrimary,
                    ),
                  ),
                  if (totalBoards > 0)
                    SizedBox(
                      width: 110,
                      height: 6,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: Row(
                          children: <Widget>[
                            for (
                              var i = 0;
                              i < recap.boardDistribution.entries.length;
                              i++
                            )
                              Expanded(
                                flex: recap.boardDistribution.entries
                                    .elementAt(i)
                                    .value
                                    .clamp(1, 999),
                                child: ColoredBox(
                                  color: boardColors[i % boardColors.length],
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
        if (recap.summaryMd.isNotEmpty) ...<Widget>[
          const SizedBox(height: 14),
          AiEditorialMarkdownView(
            markdown: recap.summaryMd,
            citationsByKey: citationsMap,
            enableHoverPopover: false,
            onSelectCitation: (c) => setState(() => _dockedCitation = c),
          ),
        ],
        // 2. Followup plot continuation cards (3px accentPrimary left bar)
        if (recap.followups.isNotEmpty) ...<Widget>[
          const SizedBox(height: 16),
          Text('已读更新 · 看完后的剧情续报', style: type.microCaps),
          const SizedBox(height: 8),
          for (final card in recap.followups)
            _FocusableCardWrapper(
              matched: _matchesFocus(
                card.citationKey != null
                    ? <String>[card.citationKey!]
                    : const [],
                '${card.title} ${card.summary}',
              ),
              hasActiveFocus: _focusedSourceKey != null,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  decoration: BoxDecoration(
                    color: tokens.bgSurface,
                    border: Border(
                      left: BorderSide(color: tokens.accentPrimary, width: 3),
                      top: BorderSide(color: tokens.borderSubtle),
                      right: BorderSide(color: tokens.borderSubtle),
                      bottom: BorderSide(color: tokens.borderSubtle),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              card.title,
                              style: type.uiLabel.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Text(
                            '+${card.deltaReplies} 新回',
                            style: type.metaMono.copyWith(
                              fontSize: 11,
                              color: tokens.accentPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        card.summary,
                        style: type.quoteBody.copyWith(
                          fontSize: 12.5,
                          color: tokens.inkSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: <Widget>[
                          if (card.keyFloor != null)
                            EditorialButton(
                              label: '直达 #${card.keyFloor} 关键楼 ↗',
                              compact: true,
                              variant: EditorialButtonVariant.ai,
                              onPressed: () => _openThreadById(
                                card.threadId,
                                title: card.title,
                                boardId: card.boardId,
                                postId: card.keyPostId,
                              ),
                            ),
                          EditorialButton(
                            label: '从上次位置续读 ↗',
                            compact: true,
                            variant: EditorialButtonVariant.subtle,
                            onPressed: () => _openThreadById(
                              card.threadId,
                              title: card.title,
                              boardId: card.boardId,
                              postId: card.lastReadPostId,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
        // 3. Missed gems cards (3px accentAi left bar)
        if (recap.missedGems.isNotEmpty) ...<Widget>[
          const SizedBox(height: 14),
          Text('未读补看 · 昨日遗珠精选', style: type.microCaps),
          const SizedBox(height: 8),
          for (final gem in recap.missedGems)
            _FocusableCardWrapper(
              matched: _matchesFocus(
                gem.citationKey != null ? <String>[gem.citationKey!] : const [],
                '${gem.title} ${gem.reason}',
              ),
              hasActiveFocus: _focusedSourceKey != null,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  decoration: BoxDecoration(
                    color: tokens.bgSurface,
                    border: Border(
                      left: BorderSide(color: tokens.accentAi, width: 3),
                      top: BorderSide(color: tokens.borderSubtle),
                      right: BorderSide(color: tokens.borderSubtle),
                      bottom: BorderSide(color: tokens.borderSubtle),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        gem.title,
                        style: type.uiLabel.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        gem.reason,
                        style: type.quoteBody.copyWith(
                          fontSize: 12.5,
                          color: tokens.inkSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      EditorialButton(
                        label: '打开补看 ↗',
                        compact: true,
                        variant: EditorialButtonVariant.subtle,
                        onPressed: () => _openThreadById(
                          gem.threadId,
                          title: gem.title,
                          boardId: gem.boardId,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
        // 4. Raw daily reading footprint ledger (DEFAULT EXPANDED!)
        if (recap.rawFootprints.isNotEmpty) ...<Widget>[
          const SizedBox(height: 16),
          DejavuSurface(
            key: const Key('recap_raw_footprint_ledger'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                InkWell(
                  key: const Key('recap_raw_footprint_header'),
                  onTap: () => setState(
                    () => _footprintLedgerExpanded = !_footprintLedgerExpanded,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          FLucideIcons.footprints,
                          size: 14,
                          color: tokens.accentPrimary,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            '当日原始浏览足迹清单（${recap.rawFootprints.length}）',
                            style: type.uiLabel.copyWith(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        Icon(
                          _footprintLedgerExpanded
                              ? FLucideIcons.chevronUp
                              : FLucideIcons.chevronDown,
                          size: 15,
                          color: tokens.inkMuted,
                        ),
                      ],
                    ),
                  ),
                ),
                if (_footprintLedgerExpanded) ...<Widget>[
                  Divider(height: 1, color: tokens.borderSubtle),
                  for (
                    var i = 0;
                    i < recap.rawFootprints.length;
                    i++
                  ) ...<Widget>[
                    if (i > 0) Divider(height: 1, color: tokens.borderSubtle),
                    _buildRawFootprintRow(
                      tokens: tokens,
                      type: type,
                      fp: recap.rawFootprints[i],
                    ),
                  ],
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildRawFootprintRow({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required RecapFootprintEntry fp,
  }) {
    final catalog = ref.read(boardCatalogProvider);
    final boardLabel = fp.boardId.isNotEmpty ? catalog.label(fp.boardId) : '论坛';
    final matched = _matchesFocus(
      fp.citationKey != null ? <String>[fp.citationKey!] : const [],
      fp.title,
    );
    return _FocusableCardWrapper(
      matched: matched,
      hasActiveFocus: _focusedSourceKey != null,
      child: InkWell(
        key: Key('raw_footprint_row_${fp.threadId}'),
        onTap: () {
          final locator = threadTitleLocator(ref, fp.lastReadPostId);
          widget.onOpenThread(
            ThreadSelection(
              threadId: fp.threadId,
              locator: locator,
              initialTitle: fp.title,
              boardId: fp.boardId,
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: tokens.bgSubtle,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                  border: Border.all(color: tokens.borderSubtle),
                ),
                child: Text(
                  boardLabel,
                  style: type.metaMono.copyWith(
                    fontSize: 10,
                    color: tokens.inkSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  fp.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.uiLabel.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (fp.staySeconds > 0) ...<Widget>[
                const SizedBox(width: 8),
                Text(
                  '${(fp.staySeconds / 60).ceil()}m',
                  style: type.metaMono.copyWith(
                    fontSize: 11,
                    color: tokens.inkMuted,
                  ),
                ),
              ],
              const SizedBox(width: 6),
              Icon(FLucideIcons.arrowRight, size: 13, color: tokens.inkMuted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPinnedTrackersShelf({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required List<LivingArtifact> pinnedDossiers,
  }) {
    final withDelta = pinnedDossiers
        .where(
          (d) =>
              d.unreadDeltaCount > 0 || d.payload.deltaNote.trim().isNotEmpty,
        )
        .toList();
    if (withDelta.isEmpty) {
      return InkWell(
        key: const Key('pinned_shelf_empty_link'),
        onTap: () => ref
            .read(activeIntelligenceTabProvider.notifier)
            .set(IntelligenceHubTab.dossiers),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: tokens.bgSurface,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            border: Border.all(color: tokens.borderSubtle),
          ),
          child: Row(
            children: <Widget>[
              Icon(FLucideIcons.star, size: 13.5, color: tokens.accentAi),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  '已钉选 ${pinnedDossiers.length} 个持续追踪专题，今日暂无新异动 · 前往管理 ↗',
                  style: type.metaMono.copyWith(
                    fontSize: 11.5,
                    color: tokens.inkMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
      child: Container(
        key: const Key('daily_pinned_trackers_shelf'),
        decoration: BoxDecoration(
          color: tokens.bgSurface,
          border: Border(
            top: BorderSide(color: tokens.accentAi, width: 2),
            left: BorderSide(color: tokens.borderSubtle),
            right: BorderSide(color: tokens.borderSubtle),
            bottom: BorderSide(color: tokens.borderSubtle),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(FLucideIcons.star, size: 14, color: tokens.accentAi),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '你的持续追踪专题 · 今日新进展',
                    style: type.uiLabel.copyWith(
                      fontWeight: FontWeight.w700,
                      color: tokens.accentAi,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final d in withDelta)
              _FocusableCardWrapper(
                matched: _matchesFocus(
                  d.payload.sources.map((s) => s.key),
                  '${d.title} ${d.payload.deltaNote}',
                ),
                hasActiveFocus: _focusedSourceKey != null,
                child: InkWell(
                  key: Key('daily_pinned_item_${d.id}'),
                  onTap: () {
                    ref
                        .read(activeIntelligenceTabProvider.notifier)
                        .set(IntelligenceHubTab.dossiers);
                    unawaited(_selectDossier(d));
                  },
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                d.title,
                                style: type.uiLabel.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (d.payload.deltaNote.isNotEmpty) ...<Widget>[
                                const SizedBox(height: 2),
                                Text(
                                  d.payload.deltaNote,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: type.quoteBody.copyWith(
                                    fontSize: 12,
                                    color: tokens.inkSecondary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (d.unreadDeltaCount > 0) ...<Widget>[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.accentAiSoft,
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rPill,
                              ),
                              border: Border.all(color: tokens.accentAiBorder),
                            ),
                            child: Text(
                              '+${d.unreadDeltaCount}',
                              style: type.metaMono.copyWith(
                                fontSize: 10.5,
                                color: tokens.accentAi,
                                fontWeight: FontWeight.w700,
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

  Widget _buildDossierDirectoryRail(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required String? selectedDossierId,
    required List<AiManagedTask> creatingDossierTasks,
    required AiOrchestratorState orchestratorState,
  }) {
    final pinned = _dossiers.where((d) => d.pinned).toList();
    final oneOff = _dossiers.where((d) => !d.pinned).toList();

    return Container(
      key: const Key('dossier_directory_rail'),
      width: 236,
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(right: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.all(12),
            child: EditorialButton(
              key: const Key('rail_new_dossier_btn'),
              label: '＋ 新建专题研究',
              variant: EditorialButtonVariant.ai,
              onPressed: () => unawaited(_openNewDossierOrAskSheet()),
            ),
          ),
          Divider(height: 1, color: tokens.borderSubtle),
          Expanded(
            child: (_dossiers.isEmpty && creatingDossierTasks.isEmpty)
                ? Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      '暂无专题档案。点击上方按钮发起一次跨帖深度调研或持续追踪。',
                      style: type.quoteBody.copyWith(
                        fontSize: 12,
                        color: tokens.inkMuted,
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 10,
                    ),
                    children: <Widget>[
                      if (creatingDossierTasks.isNotEmpty) ...<Widget>[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 2, 8, 6),
                          child: Text(
                            '● 正在编研',
                            style: type.microCaps.copyWith(
                              color: tokens.accentAi,
                            ),
                          ),
                        ),
                        for (final task in creatingDossierTasks)
                          _LiveDossierRailRow(
                            task: task,
                            selected:
                                selectedDossierId == task.targetRoute.dossierId,
                            onTap: () {
                              final id = task.targetRoute.dossierId ?? task.id;
                              unawaited(_selectDossierId(id));
                            },
                          ),
                        const SizedBox(height: 12),
                      ],
                      if (pinned.isNotEmpty) ...<Widget>[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 2, 8, 6),
                          child: Text(
                            '★ 持续追踪（联动日报）',
                            style: type.microCaps.copyWith(
                              color: tokens.accentAi,
                            ),
                          ),
                        ),
                        for (final d in pinned)
                          _DossierRailRow(
                            dossier: d,
                            selected: d.id == selectedDossierId,
                            isRunning:
                                orchestratorState
                                    .taskById(
                                      AiTaskOrchestrator.dossierKey(d.id),
                                    )
                                    ?.isRunning ??
                                false,
                            onTap: () => unawaited(_selectDossier(d)),
                          ),
                        const SizedBox(height: 12),
                      ],
                      if (oneOff.isNotEmpty) ...<Widget>[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 2, 8, 6),
                          child: Text(
                            '一次性深度调研',
                            style: type.microCaps.copyWith(
                              color: tokens.inkMuted,
                            ),
                          ),
                        ),
                        for (final d in oneOff)
                          _DossierRailRow(
                            dossier: d,
                            selected: d.id == selectedDossierId,
                            isRunning:
                                orchestratorState
                                    .taskById(
                                      AiTaskOrchestrator.dossierKey(d.id),
                                    )
                                    ?.isRunning ??
                                false,
                            onTap: () => unawaited(_selectDossier(d)),
                          ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildDossierBody(
    BuildContext context, {
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required AppSettings settings,
    required bool isWide,
    required LivingArtifact? dossier,
    required String? selectedDossierId,
    required AiManagedTask? selectedDossierTask,
    required List<AiManagedTask> creatingDossierTasks,
    required AiManagedTask? qaTask,
    required Object? activeError,
    required ArtifactSourceEntry? focusedSource,
    required Map<String, EditorialCitationData> citationsMap,
  }) {
    final activeLiveTask =
        selectedDossierTask != null &&
            (selectedDossierTask.isRunning || selectedDossierTask.isInterrupted)
        ? selectedDossierTask
        : (dossier == null ? creatingDossierTasks.firstOrNull : null);
    final showLiveResearchCard =
        activeLiveTask != null && activeLiveTask.isRunning;
    final showInterruptedDossier =
        activeLiveTask != null && activeLiveTask.isInterrupted;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: DejavuThemeTokens.maxReadingWidth,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Compact horizontal selector strip on narrow screens
              if (!isWide) ...<Widget>[
                SizedBox(
                  height: 36,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: <Widget>[
                      EditorialButton(
                        label: '＋ 新建',
                        compact: true,
                        variant: EditorialButtonVariant.ai,
                        onPressed: () => unawaited(_openNewDossierOrAskSheet()),
                      ),
                      const SizedBox(width: 8),
                      for (final task in creatingDossierTasks) ...<Widget>[
                        InkWell(
                          key: Key('dossier_chip_live_${task.id}'),
                          onTap: () => unawaited(
                            _selectDossierId(
                              task.targetRoute.dossierId ?? task.id,
                            ),
                          ),
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rPill,
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.accentAiSoft,
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rPill,
                              ),
                              border: Border.all(color: tokens.accentAiBorder),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                AiStatusBreathingDot(
                                  running: task.isRunning,
                                  size: 5.5,
                                  color: task.isInterrupted
                                      ? tokens.semanticDanger
                                      : tokens.accentAi,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '${task.shortTitle} · ${task.isInterrupted ? '中断' : '编研中'}',
                                  style: type.uiLabel.copyWith(
                                    fontSize: 12,
                                    color: tokens.accentAi,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      for (final d in _dossiers) ...<Widget>[
                        InkWell(
                          onTap: () => unawaited(_selectDossier(d)),
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rPill,
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: d.id == dossier?.id
                                  ? tokens.accentAiSoft
                                  : tokens.bgSurface,
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rPill,
                              ),
                              border: Border.all(
                                color: d.id == dossier?.id
                                    ? tokens.accentAiBorder
                                    : tokens.borderSubtle,
                              ),
                            ),
                            child: Text(
                              '${d.pinned ? '★ ' : ''}${d.title}',
                              style: type.uiLabel.copyWith(
                                fontSize: 12,
                                color: d.id == dossier?.id
                                    ? tokens.accentAi
                                    : tokens.inkSecondary,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],
              if (_concurrencyNotice != null) ...<Widget>[
                AiConcurrencyLimitBanner(
                  message: _concurrencyNotice!,
                  onDismiss: () => setState(() => _concurrencyNotice = null),
                  onManageQueue: () => ref
                      .read(aiTaskNavigationHandleProvider)
                      .openQueueSheet
                      ?.call(),
                ),
                const SizedBox(height: 12),
              ],
              if (_toastNotice != null) ...<Widget>[
                EditorialStatusBanner(
                  message: _toastNotice!,
                  tone: EditorialBannerTone.ai,
                  actionLabel: '知道了',
                  onAction: () => setState(() => _toastNotice = null),
                ),
                const SizedBox(height: 12),
              ],
              if (activeError != null) ...<Widget>[
                _buildErrorBanner(tokens, type, activeError),
                const SizedBox(height: 12),
              ],
              if (focusedSource != null) ...<Widget>[
                SourceFocusBanner(
                  source: focusedSource,
                  onPreview: () => setState(
                    () =>
                        _dockedCitation = _citationDataForSource(focusedSource),
                  ),
                  onClear: () => setState(() => _focusedSourceKey = null),
                ),
                const SizedBox(height: 12),
              ],
              if (showInterruptedDossier) ...<Widget>[
                _buildInterruptedTaskBanner(activeLiveTask),
                const SizedBox(height: 14),
              ],
              if (showLiveResearchCard) ...<Widget>[
                _buildLiveDossierResearchCard(
                  tokens: tokens,
                  type: type,
                  task: activeLiveTask,
                ),
                const SizedBox(height: 16),
              ],
              if (dossier == null &&
                  !showLiveResearchCard &&
                  !showInterruptedDossier)
                DejavuSurface(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '尚无专题活档案',
                        style: type.sectionHeading.copyWith(fontSize: 17),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '点击「＋ 新建专题研究」，输入自然语言研究目标（如硬件实测、二手行情或社区长线争议），AI 将自主搜帖翻楼并生成含正反方亲历光谱的活档案。',
                        style: type.quoteBody.copyWith(
                          color: tokens.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                )
              else if (dossier != null)
                _buildDossierDetail(
                  tokens: tokens,
                  type: type,
                  settings: settings,
                  dossier: dossier,
                  dossierRunning: showLiveResearchCard,
                  qaTask: qaTask,
                  citationsMap: citationsMap,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLiveDossierResearchCard({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required AiManagedTask task,
  }) {
    final orchestrator = ref.read(aiTaskOrchestratorProvider.notifier);
    final buffer = orchestrator.streamBufferFor(task.id);
    final ledger = task.ledger;
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final elapsedMs = task.liveElapsedMs(nowMs);
    final brief = task.replayPayload?.dossierBrief ?? '';

    return ClipRRect(
      key: Key('live_dossier_card_${task.id}'),
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
      child: Container(
        decoration: BoxDecoration(
          color: tokens.bgSurface,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          border: Border.all(color: tokens.accentAiBorder),
        ),
        child: Stack(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const AiStatusBreathingDot(running: true, size: 6.5),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          '${task.title} · 编研中',
                          style: type.sectionHeading.copyWith(fontSize: 17),
                        ),
                      ),
                    ],
                  ),
                  if (brief.trim().isNotEmpty) ...<Widget>[
                    const SizedBox(height: 5),
                    Text(
                      brief.trim(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: type.quoteBody.copyWith(
                        fontSize: 12.5,
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  EditorialLiveStepLedger(
                    phase: mapAiRunPhase(ledger?.phase ?? AiRunPhase.tooling),
                    headline: ledger?.headline ?? '正在自主跨帖调研…',
                    steps: ledger == null
                        ? const <EditorialLiveStep>[]
                        : mapAiStepEntries(ledger.steps),
                    elapsedMs: elapsedMs,
                    effortLabel: ledger?.effortLabel,
                    onStop: () => orchestrator.cancel(task.id),
                    onSkipTool: (tool) =>
                        orchestrator.requestSkipTool(task.id, tool),
                  ),
                  if (buffer != null) ...<Widget>[
                    const SizedBox(height: 10),
                    StreamingAiMarkdown(
                      buffer: buffer,
                      placeholder: const SizedBox.shrink(),
                    ),
                  ] else if (task.streamedText.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 10),
                    AiEditorialMarkdownView(
                      markdown: task.streamedText,
                      isStreaming: true,
                    ),
                  ],
                ],
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 2,
              child: EditorialAiHairline(
                phase: mapAiRunPhase(ledger?.phase ?? AiRunPhase.tooling),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDossierDetail({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required AppSettings settings,
    required LivingArtifact dossier,
    required bool dossierRunning,
    required AiManagedTask? qaTask,
    required Map<String, EditorialCitationData> citationsMap,
  }) {
    final p = dossier.payload;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          dossier.pinned
              ? 'PINNED LIVING DOSSIER · 持续追踪'
              : 'LIVING DOSSIER · 深度调研',
          style: type.microCaps.copyWith(color: tokens.accentAi),
        ),
        const SizedBox(height: 4),
        Text(dossier.title, style: type.masthead.copyWith(fontSize: 22)),
        if (dossier.brief.isNotEmpty) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            dossier.brief,
            style: type.quoteBody.copyWith(color: tokens.inkSecondary),
          ),
        ],
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            EditorialButton(
              key: const Key('dossier_pin_toggle_btn'),
              label: dossier.pinned ? '★ 持续追踪中' : '☆ 开启持续追踪',
              compact: true,
              variant: dossier.pinned
                  ? EditorialButtonVariant.ai
                  : EditorialButtonVariant.subtle,
              onPressed: () => unawaited(_togglePinDossier(dossier)),
            ),
            EditorialButton(
              key: const Key('dossier_export_md_btn'),
              label: '导出 .md',
              icon: FLucideIcons.download,
              compact: true,
              variant: EditorialButtonVariant.subtle,
              onPressed: () => unawaited(_exportArtifact(dossier)),
            ),
            AiEffortSplitActionButton(
              selected: _effectiveDossierEffort(settings),
              isLocalOverride: _dossierEffortOverride != null,
              effortKey: const Key('hub_dossier_effort_selector'),
              actionKey: const Key('dossier_refresh_btn'),
              label: '检查新进展',
              icon: FLucideIcons.refreshCw,
              compact: true,
              variant: EditorialButtonVariant.ai,
              effortEnabled: !dossierRunning,
              actionEnabled: !dossierRunning,
              onEffortChanged: (effort) => setState(
                () => _dossierEffortOverride =
                    effort == settings.llmReasoningEffort ? null : effort,
              ),
              onPressed: dossierRunning
                  ? null
                  : () => unawaited(_refreshSelectedDossier(dossier)),
            ),
            if (p.steps.isNotEmpty)
              _TrajectoryToggleChip(
                key: const Key('dossier_trajectory_toggle'),
                stepCount: p.steps.length,
                elapsedMs: p.elapsedMs,
                expanded: _dossierLedgerExpanded,
                onTap: () => setState(
                  () => _dossierLedgerExpanded = !_dossierLedgerExpanded,
                ),
              ),
          ],
        ),
        if (_dossierLedgerExpanded && p.steps.isNotEmpty) ...<Widget>[
          const SizedBox(height: 10),
          EditorialLiveStepLedger(
            phase: EditorialAiProgressPhase.completed,
            headline: p.auditSummary,
            receiptSummary: p.auditSummary,
            steps: mapAiStepEntries(p.steps),
            elapsedMs: p.elapsedMs,
            initiallyExpanded: true,
          ),
        ],
        if (p.deltaNote.trim().isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: tokens.accentAiSoft,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(color: tokens.accentAiBorder),
            ),
            child: Text(
              '最新增量动态：${p.deltaNote}',
              style: type.uiLabel.copyWith(
                fontSize: 12.5,
                color: tokens.inkPrimary,
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (p.summaryMd.trim().isEmpty)
          DejavuSurface(
            padding: const EdgeInsets.all(16),
            child: Text(
              '此追踪专题尚未生成首次研判报告，点击上方「↻ 检查新进展」立即开始自主跨帖调研。',
              style: type.quoteBody.copyWith(color: tokens.inkSecondary),
            ),
          )
        else ...<Widget>[
          _FocusableCardWrapper(
            matched: _matchesFocus(const [], p.summaryMd),
            hasActiveFocus: _focusedSourceKey != null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text('核心研判', style: type.microCaps),
                const SizedBox(height: 6),
                AiEditorialMarkdownView(
                  markdown: p.summaryMd,
                  citationsByKey: citationsMap,
                  enableHoverPopover: false,
                  onSelectCitation: (c) => setState(() => _dockedCitation = c),
                ),
              ],
            ),
          ),
          if (p.consensusMd.isNotEmpty || p.minorityMd.isNotEmpty) ...<Widget>[
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, constraints) {
                final sideBySide = constraints.maxWidth >= 560;
                final consensusCard = _SpectrumCard(
                  title: '◉ 主流共识',
                  accent: tokens.semanticPositive,
                  markdown: p.consensusMd.isEmpty
                      ? '暂无明显主流一致结论。'
                      : p.consensusMd,
                  citationsMap: citationsMap,
                  matched: _matchesFocus(const [], p.consensusMd),
                  hasActiveFocus: _focusedSourceKey != null,
                  onSelectCitation: (c) => setState(() => _dockedCitation = c),
                );
                final minorityCard = _SpectrumCard(
                  title: '◈ 少数派与反方亲历',
                  accent: tokens.accentPrimary,
                  markdown: p.minorityMd.isEmpty ? '暂无显著反方亲历记录。' : p.minorityMd,
                  citationsMap: citationsMap,
                  matched: _matchesFocus(const [], p.minorityMd),
                  hasActiveFocus: _focusedSourceKey != null,
                  onSelectCitation: (c) => setState(() => _dockedCitation = c),
                );
                if (sideBySide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(child: consensusCard),
                      const SizedBox(width: 12),
                      Expanded(child: minorityCard),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    consensusCard,
                    const SizedBox(height: 10),
                    minorityCard,
                  ],
                );
              },
            ),
          ],
        ],
        if (dossier.qaTurns.isNotEmpty) ...<Widget>[
          const SizedBox(height: 20),
          _buildQaTurnsSection(
            tokens: tokens,
            type: type,
            artifact: dossier,
            citationsMap: citationsMap,
          ),
        ],
        if (qaTask != null && qaTask.isRunning) ...<Widget>[
          const SizedBox(height: 18),
          _buildRunningQaPlaceholder(tokens, type, qaTask),
        ],
      ],
    );
  }

  Widget _buildQaTurnsSection({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required LivingArtifact artifact,
    required Map<String, EditorialCitationData> citationsMap,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EditorialDatelineRule(
          leading: 'GROUNDED FOLLOW-UP',
          trailing: '${artifact.qaTurns.length} 轮追问',
        ),
        const SizedBox(height: 12),
        for (final turn in artifact.qaTurns) ...<Widget>[
          Align(
            alignment: Alignment.centerRight,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: tokens.bgSubtle,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                border: Border.all(color: tokens.borderSubtle),
              ),
              child: Text(
                turn.question,
                style: type.uiLabel.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.only(left: 12),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(color: tokens.accentAiBorder, width: 2),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (turn.steps.isNotEmpty || turn.elapsedMs > 0) ...<Widget>[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: _TrajectoryToggleChip(
                      key: Key('qa_turn_trajectory_toggle_${turn.id}'),
                      stepCount: turn.steps.length,
                      elapsedMs: turn.elapsedMs,
                      expanded: _qaTurnLedgerExpanded[turn.id] ?? false,
                      onTap: () => setState(() {
                        _qaTurnLedgerExpanded[turn.id] =
                            !(_qaTurnLedgerExpanded[turn.id] ?? false);
                      }),
                    ),
                  ),
                  if ((_qaTurnLedgerExpanded[turn.id] ?? false) &&
                      turn.steps.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 6),
                    EditorialLiveStepLedger(
                      phase: EditorialAiProgressPhase.completed,
                      headline: turn.auditSummary,
                      receiptSummary: turn.auditSummary,
                      steps: mapAiStepEntries(turn.steps),
                      elapsedMs: turn.elapsedMs,
                      initiallyExpanded: true,
                    ),
                  ],
                  const SizedBox(height: 6),
                ],
                AiEditorialMarkdownView(
                  markdown: turn.answerMd,
                  citationsByKey: citationsMap,
                  enableHoverPopover: false,
                  onSelectCitation: (c) => setState(() => _dockedCitation = c),
                ),
                if (turn.isGlobalAsk) ...<Widget>[
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: EditorialButton(
                      key: Key('promote_turn_${turn.id}'),
                      label: '升格为专题档案 ↗',
                      compact: true,
                      variant: EditorialButtonVariant.subtle,
                      onPressed: () => unawaited(
                        _promoteTurnToDossier(turn, artifact.payload.sources),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
      ],
    );
  }

  Widget _buildErrorBanner(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    Object err,
  ) {
    if (err is LlmOutputLimitException) {
      return EditorialStatusBanner(
        message: '回答触发单次输出上限（${err.limit} Token），已完整保留旧档案。',
        tone: EditorialBannerTone.warn,
        wrapActionOnNarrow: true,
        actionLabel: '调整输出上限',
        onAction: () =>
            unawaited(AiEngineSettingsPage.openAtOutputLimit(context)),
      );
    }
    final text = err is LlmException ? err.message : '$err';
    return EditorialStatusBanner(
      message: text,
      tone: EditorialBannerTone.danger,
      wrapActionOnNarrow: true,
      actionLabel: '前往设置',
      onAction: widget.onOpenSettings,
    );
  }

  String _formatHm(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
}

class _TwoCorePillSwitch extends StatelessWidget {
  const _TwoCorePillSwitch({
    required this.active,
    required this.dossierCount,
    required this.onChange,
    this.showDailyDot = false,
    this.dailyDotRunning = false,
    this.showDossierDot = false,
    this.dossierDotRunning = false,
  });

  final IntelligenceHubTab active;
  final int dossierCount;
  final ValueChanged<IntelligenceHubTab> onChange;
  final bool showDailyDot;
  final bool dailyDotRunning;
  final bool showDossierDot;
  final bool dossierDotRunning;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: tokens.bgSubtle,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm + 2),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (final choice in IntelligenceHubTab.values)
            () {
              final hasDot = choice == IntelligenceHubTab.daily
                  ? showDailyDot
                  : showDossierDot;
              final dotRunning = choice == IntelligenceHubTab.daily
                  ? dailyDotRunning
                  : dossierDotRunning;
              return InkWell(
                key: Key('hub_tab_${choice.name}'),
                onTap: () => onChange(choice),
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                child: AnimatedContainer(
                  duration: DejavuMotion.micro(context),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4.5,
                  ),
                  decoration: BoxDecoration(
                    color: active == choice
                        ? tokens.bgSurface
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                    border: Border.all(
                      color: active == choice
                          ? tokens.accentAiBorder
                          : Colors.transparent,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        choice == IntelligenceHubTab.dossiers &&
                                dossierCount > 0
                            ? '${choice.title} $dossierCount'
                            : choice.title,
                        style: type.uiLabel.copyWith(
                          fontSize: 12,
                          fontWeight: active == choice
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: active == choice
                              ? tokens.accentAi
                              : tokens.inkSecondary,
                        ),
                      ),
                      if (hasDot) ...<Widget>[
                        const SizedBox(width: 5),
                        AiStatusBreathingDot(
                          key: Key('hub_tab_dot_${choice.name}'),
                          running: dotRunning,
                          size: 5.5,
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }(),
        ],
      ),
    );
  }
}

/// Zero-capsule editorial underline tab ribbon for historical dates with footprint.
class _HistoricalUnderlineRibbon extends StatelessWidget {
  const _HistoricalUnderlineRibbon({
    required this.active,
    required this.readCount,
    required this.followupCount,
    required this.onSelect,
  });

  final _HistoricalSubTab active;
  final int readCount;
  final int followupCount;
  final ValueChanged<_HistoricalSubTab> onSelect;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final recapLabel = followupCount > 0
        ? '个人回顾（$readCount 篇 · $followupCount 追更）'
        : (readCount > 0 ? '个人回顾（$readCount 篇）' : '个人回顾');

    Widget buildTab({
      required Key key,
      required String label,
      required bool selected,
      required Color accent,
      required bool showDot,
      required VoidCallback onTap,
    }) {
      return InkWell(
        key: key,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: selected ? accent : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (showDot) ...<Widget>[
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: tokens.accentPrimary,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: type.uiLabel.copyWith(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? accent : tokens.inkSecondary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      key: const Key('historical_underline_ribbon'),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Wrap(
        spacing: 20,
        children: <Widget>[
          buildTab(
            key: const Key('historical_tab_timeline'),
            label: '活版时间轴',
            selected: active == _HistoricalSubTab.timeline,
            accent: tokens.accentAi,
            showDot: false,
            onTap: () => onSelect(_HistoricalSubTab.timeline),
          ),
          buildTab(
            key: const Key('historical_tab_recap'),
            label: recapLabel,
            selected: active == _HistoricalSubTab.recap,
            accent: tokens.accentPrimary,
            showDot: true,
            onTap: () => onSelect(_HistoricalSubTab.recap),
          ),
        ],
      ),
    );
  }
}

class _TrajectoryToggleChip extends StatelessWidget {
  const _TrajectoryToggleChip({
    required this.stepCount,
    required this.elapsedMs,
    required this.expanded,
    required this.onTap,
    super.key,
  });

  final int stepCount;
  final int elapsedMs;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final sec = (elapsedMs / 1000).toStringAsFixed(1);
    final meta = stepCount > 0 ? '$stepCount步 · ${sec}s' : '${sec}s';
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: expanded ? tokens.accentAiSoft : tokens.bgSubtle,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
          border: Border.all(
            color: expanded ? tokens.accentAiBorder : tokens.borderSubtle,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Flexible(
              child: Text(
                '轨迹 · $meta',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.metaMono.copyWith(
                  fontSize: 10.5,
                  color: expanded ? tokens.accentAi : tokens.inkMuted,
                  fontWeight: expanded ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 3),
            Icon(
              expanded ? FLucideIcons.chevronUp : FLucideIcons.chevronDown,
              size: 12,
              color: expanded ? tokens.accentAi : tokens.inkMuted,
            ),
          ],
        ),
      ),
    );
  }
}

class _TimelineDeltaNodeCard extends StatefulWidget {
  const _TimelineDeltaNodeCard({
    required this.entry,
    required this.isLatest,
    required this.isLast,
    required this.ledgerExpanded,
    required this.onToggleLedger,
    required this.focusedSourceKey,
    required this.matchesFocus,
    required this.citationsMap,
    required this.catalog,
    required this.showDebugShortcut,
    required this.onInspectRun,
    required this.onOpenCatalogThread,
    required this.onSelectCitation,
    required this.onPromoteTopic,
  });

  final TimelineDeltaEntry entry;
  final bool isLatest;
  final bool isLast;
  final bool ledgerExpanded;
  final VoidCallback onToggleLedger;
  final String? focusedSourceKey;
  final bool Function(Iterable<String> keys, String rawText) matchesFocus;
  final Map<String, EditorialCitationData> citationsMap;
  final BoardCatalog catalog;
  final bool showDebugShortcut;
  final VoidCallback onInspectRun;
  final ValueChanged<DeltaCatalogEntry> onOpenCatalogThread;
  final ValueChanged<EditorialCitationData> onSelectCitation;
  final ValueChanged<String> onPromoteTopic;

  @override
  State<_TimelineDeltaNodeCard> createState() => _TimelineDeltaNodeCardState();
}

class _TimelineDeltaNodeCardState extends State<_TimelineDeltaNodeCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final e = widget.entry;
    final hasFocus = widget.focusedSourceKey != null;
    final baseOpacity = (widget.isLatest || _hovered || hasFocus) ? 1.0 : 0.84;

    final dotSize = widget.isLatest ? 10.0 : 8.0;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedOpacity(
        opacity: baseOpacity,
        duration: const Duration(milliseconds: 160),
        child: Stack(
          children: <Widget>[
            if (!widget.isLast)
              Positioned(
                left: 8.5,
                top: 5 + dotSize,
                bottom: 0,
                child: Container(width: 1, color: tokens.borderStrong),
              ),
            Positioned(
              left: 9 - dotSize / 2,
              top: 5,
              child: Container(
                width: dotSize,
                height: dotSize,
                decoration: BoxDecoration(
                  color: widget.isLatest
                      ? tokens.accentAi
                      : tokens.borderStrong,
                  shape: BoxShape.circle,
                  border: widget.isLatest
                      ? Border.all(color: tokens.accentAiSoft, width: 3)
                      : null,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(26, 0, 0, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  // Header label row with independent node-level trajectory toggle
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      Text(
                        e.windowLabel,
                        style: type.metaMono.copyWith(
                          fontSize: 11.5,
                          fontWeight: widget.isLatest
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: widget.isLatest
                              ? tokens.accentAi
                              : tokens.inkSecondary,
                        ),
                      ),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          if (e.steps.isNotEmpty || e.elapsedMs > 0)
                            _TrajectoryToggleChip(
                              key: Key('node_trajectory_toggle_${e.id}'),
                              stepCount: e.steps.length,
                              elapsedMs: e.elapsedMs,
                              expanded: widget.ledgerExpanded,
                              onTap: widget.onToggleLedger,
                            ),
                          if (widget.showDebugShortcut)
                            Tooltip(
                              message: '查看本次 AI 调试链路',
                              child: InkWell(
                                key: Key('node_debug_trace_btn_${e.id}'),
                                borderRadius: BorderRadius.circular(
                                  DejavuThemeTokens.rXs,
                                ),
                                onTap: widget.onInspectRun,
                                child: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: Icon(
                                    FLucideIcons.activity,
                                    size: 14,
                                    color: tokens.accentAi,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                  if (widget.ledgerExpanded && e.steps.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 8),
                    Container(
                      key: Key('node_trajectory_ledger_${e.id}'),
                      padding: const EdgeInsets.only(bottom: 4),
                      child: EditorialLiveStepLedger(
                        phase: EditorialAiProgressPhase.completed,
                        headline: e.auditSummary,
                        receiptSummary: e.auditSummary,
                        steps: mapAiStepEntries(e.steps),
                        elapsedMs: e.elapsedMs,
                        initiallyExpanded: true,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  if (e.items.isNotEmpty)
                    for (final item in e.items)
                      _buildDeltaItem(tokens, type, item)
                  else
                    _FocusableCardWrapper(
                      matched: widget.matchesFocus(const [], e.markdown),
                      hasActiveFocus: hasFocus,
                      child: AiEditorialMarkdownView(
                        markdown: e.markdown,
                        citationsByKey: widget.citationsMap,
                        enableHoverPopover: false,
                        onSelectCitation: widget.onSelectCitation,
                      ),
                    ),
                  if (e.scannedCatalog.isNotEmpty)
                    DeltaScannedCatalogStrip(
                      entryId: e.id,
                      entries: e.scannedCatalog,
                      catalog: widget.catalog,
                      onOpenThread: widget.onOpenCatalogThread,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDeltaItem(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    TimelineDeltaItem item,
  ) {
    final hasFocus = widget.focusedSourceKey != null;
    final matched = widget.matchesFocus(
      item.citationKeys,
      '${item.headline} ${item.body}',
    );
    final tagColor = switch (item.tag) {
      '剧情反转' || '已读追更' => tokens.accentPrimary,
      '行情异动' => tokens.semanticPositive,
      _ => tokens.accentAi,
    };

    return _FocusableCardWrapper(
      matched: matched,
      hasActiveFocus: hasFocus,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: (hasFocus && matched) ? tokens.accentAiSoft : tokens.bgSurface,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          border: Border.all(
            color: (hasFocus && matched)
                ? tokens.accentAiBorder
                : tokens.borderSubtle,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Wrap(
              spacing: 7,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                if (item.tag.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.softTint(tagColor),
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rXs,
                      ),
                      border: Border.all(color: tokens.softBorder(tagColor)),
                    ),
                    child: Text(
                      item.tag,
                      style: type.metaMono.copyWith(
                        fontSize: 10,
                        color: tagColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                Text(
                  item.headline,
                  style: type.uiLabel.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            if (item.body.isNotEmpty) ...<Widget>[
              const SizedBox(height: 6),
              AiEditorialMarkdownView(
                markdown: item.body,
                citationsByKey: widget.citationsMap,
                enableHoverPopover: false,
                onSelectCitation: widget.onSelectCitation,
              ),
            ],
            if (item.promoteTopicHint != null &&
                item.promoteTopicHint!.isNotEmpty) ...<Widget>[
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerRight,
                child: InkWell(
                  onTap: () => widget.onPromoteTopic(item.promoteTopicHint!),
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    child: Text(
                      '深挖成专题 ↗',
                      style: type.metaMono.copyWith(
                        fontSize: 11,
                        color: tokens.accentAi,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _FocusableCardWrapper extends StatelessWidget {
  const _FocusableCardWrapper({
    required this.matched,
    required this.hasActiveFocus,
    required this.child,
  });

  final bool matched;
  final bool hasActiveFocus;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    if (!hasActiveFocus) return child;
    return AnimatedOpacity(
      opacity: matched ? 1.0 : 0.30,
      duration: const Duration(milliseconds: 180),
      child: matched
          ? Container(
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: tokens.accentAi, width: 2),
                ),
              ),
              padding: const EdgeInsets.only(left: 6),
              child: child,
            )
          : child,
    );
  }
}

class _LiveDossierRailRow extends StatelessWidget {
  const _LiveDossierRailRow({
    required this.task,
    required this.selected,
    required this.onTap,
  });

  final AiManagedTask task;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return InkWell(
      key: Key('dossier_rail_live_${task.id}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
      child: Container(
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? tokens.accentAiSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          border: Border.all(
            color: selected ? tokens.accentAiBorder : tokens.borderSubtle,
          ),
        ),
        child: Row(
          children: <Widget>[
            AiStatusBreathingDot(
              running: task.isRunning,
              size: 6,
              color: task.isInterrupted
                  ? tokens.semanticDanger
                  : tokens.accentAi,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                task.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.uiLabel.copyWith(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.inkPrimary,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              task.isInterrupted
                  ? '中断'
                  : (task.stepRatioLabel.isNotEmpty
                        ? task.stepRatioLabel
                        : '编研'),
              style: type.metaMono.copyWith(
                fontSize: 10,
                color: task.isInterrupted
                    ? tokens.semanticDanger
                    : tokens.accentAi,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DossierRailRow extends StatelessWidget {
  const _DossierRailRow({
    required this.dossier,
    required this.selected,
    required this.onTap,
    this.isRunning = false,
  });

  final LivingArtifact dossier;
  final bool selected;
  final VoidCallback onTap;
  final bool isRunning;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return InkWell(
      key: Key('dossier_rail_row_${dossier.id}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
      child: Container(
        margin: const EdgeInsets.only(bottom: 3),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? tokens.bgActive : Colors.transparent,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        ),
        child: Row(
          children: <Widget>[
            if (isRunning) ...<Widget>[
              const AiStatusBreathingDot(running: true, size: 5.5),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Text(
                dossier.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.uiLabel.copyWith(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? tokens.inkPrimary : tokens.inkSecondary,
                ),
              ),
            ),
            if (dossier.unreadDeltaCount > 0) ...<Widget>[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: tokens.accentAiSoft,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
                  border: Border.all(color: tokens.accentAiBorder),
                ),
                child: Text(
                  '+${dossier.unreadDeltaCount}',
                  style: type.metaMono.copyWith(
                    fontSize: 10,
                    color: tokens.accentAi,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SpectrumCard extends StatelessWidget {
  const _SpectrumCard({
    required this.title,
    required this.accent,
    required this.markdown,
    required this.citationsMap,
    required this.matched,
    required this.hasActiveFocus,
    required this.onSelectCitation,
  });

  final String title;
  final Color accent;
  final String markdown;
  final Map<String, EditorialCitationData> citationsMap;
  final bool matched;
  final bool hasActiveFocus;
  final ValueChanged<EditorialCitationData> onSelectCitation;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return _FocusableCardWrapper(
      matched: matched,
      hasActiveFocus: hasActiveFocus,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: tokens.bgSurface,
            border: Border(
              top: BorderSide(color: accent, width: 2),
              left: BorderSide(color: tokens.borderSubtle),
              right: BorderSide(color: tokens.borderSubtle),
              bottom: BorderSide(color: tokens.borderSubtle),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                title,
                style: type.uiLabel.copyWith(
                  fontWeight: FontWeight.w700,
                  color: accent,
                  fontSize: 12.5,
                ),
              ),
              const SizedBox(height: 6),
              AiEditorialMarkdownView(
                markdown: markdown,
                citationsByKey: citationsMap,
                enableHoverPopover: false,
                onSelectCitation: onSelectCitation,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
