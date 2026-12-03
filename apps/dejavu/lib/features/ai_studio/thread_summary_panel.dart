import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/settings_state.dart';
import '../reader/thread_reader_pane.dart';
import '../settings/settings_subpages.dart' show AiEngineSettingsPage;
import 'ai_studio_ui_bridge.dart';
import 'forum_agent_context.dart';
import 'forum_intelligence_source.dart';
import 'markdown_editorial_view.dart';
import 'streaming_markdown.dart';

enum AiStudioTab { summary, qa }

/// Dockable 3rd-pane (desktop) & architectural 3-detent sheet (mobile) AI Studio:
/// - Mode 1: **脉络总结** with 4 editorial lenses (综合脉络 / 争议与正反方 / 干货清单 / 买卖验机估价),
///   40ms frame-coalesced streaming, mid-stream cancel preserving prior cache, and `+X 新楼更新`.
/// - Mode 2: **追问本帖** interactive multi-turn grounded Q&A with context-aware starter chips,
///   floor-focus context pill, and claim-level verifiable `[n]` citation chips (hover preview + jump).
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
  final String? initialFocusedPostId;
  final int? initialFocusedFloor;
  final String? initialQuestion;

  @override
  ConsumerState<ThreadSummaryPanel> createState() => _ThreadSummaryPanelState();
}

class _ThreadSummaryPanelState extends ConsumerState<ThreadSummaryPanel> {
  AiStudioTab _activeTab = AiStudioTab.summary;

  // Summary state
  StoredSummary? _cached;
  SummaryMode _mode = SummaryMode.standard;
  String? _resolvedBoard;
  String? get _boardId {
    final selected = widget.selection.boardId;
    return selected == null || selected.isEmpty ? _resolvedBoard : selected;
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
      _mode = _defaultModeForBoard(_boardId);
    });
  }

  bool _loadingCache = true;
  bool _generating = false;
  AiStageProgress _progress = const AiStageProgress(
    stepIndex: 1,
    totalSteps: 2,
    fraction: 0,
    title: '整理全帖楼层',
    detail: '读取本地缓存',
  );
  AiStageProgress _qaProgress = const AiStageProgress(
    stepIndex: 1,
    totalSteps: 2,
    fraction: 0,
    title: '整理追问上下文',
    detail: '读取本地缓存',
  );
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
    final cached = _cached;
    if (cached == null) return;
    final registry = _prompts;
    if (registry.forMode(cached.mode) == null) return;
    final prompt = await registry.resolveMode(
      cached.mode,
      variables: {'board_name': _boardName},
    );
    if (mounted && identical(cached, _cached)) {
      setState(() => _currentHash = prompt.promptHash);
    }
  }

  int? _editing;
  String? _currentHash;
  PromptRegistry get _prompts => ref
      .read(boardIntelligenceProvider)
      .prompts(
        store: ref.read(promptOverrideStoreProvider),
        userInterests: ref.read(appSettingsProvider).aiUserInterests,
      );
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

  Widget _buildLedgerCard({
    required AiStepLedgerSnapshot? ledger,
    required AiStageProgress fallbackProgress,
    required bool running,
    required VoidCallback onStop,
    required Set<String> skippedTools,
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
      phase: phase,
      headline: headline,
      steps: steps,
      elapsedMs: ledger?.elapsedMs ?? 0,
      receiptSummary: receipt,
      onStop: running ? onStop : null,
      onSkipTool: running
          ? (toolName) => setState(() => skippedTools.add(toolName))
          : null,
    );
  }

  AiStepLedgerSnapshot? _summaryLedger;
  AiStepLedgerSnapshot? _qaLedger;
  final Set<String> _summarySkippedTools = <String>{};
  final Set<String> _qaSkippedTools = <String>{};
  bool? _sessionWebSearchOverride;

  bool _isSessionWebSearchOn(AppSettings settings) =>
      _sessionWebSearchOverride ??
      (settings.webSearchMode != AiWebSearchMode.off);

  AiWebSearchConfig _effectiveWebSearchConfig(AppSettings settings) {
    final on = _isSessionWebSearchOn(settings);
    if (!on) {
      return settings.toWebSearchConfig(sessionEnabled: false);
    }
    // If global preference was off and user flipped session toggle ON, use auto.
    final mode = settings.webSearchMode == AiWebSearchMode.off
        ? AiWebSearchMode.auto
        : settings.webSearchMode;
    return AiWebSearchConfig(
      mode: mode,
      searxngUrl: settings.searxngUrl.trim(),
      allowJinaReader: settings.allowJinaReader,
    );
  }

  ForumAgentContext _buildAgentContext(
    List<Post> posts,
    Map<int, String> postIdsBySeq,
  ) {
    final repo = ref.read(forumRepositoryProvider);
    final source = ForumIntelligenceSource(
      repo,
      ref.read(summaryStoreProvider),
      ref.read(hotRadarStoreProvider),
      () => ref.read(boardIntelligenceProvider),
    );
    return ForumAgentContext(
      repository: repo,
      intelligenceSource: source,
      currentThreadId: widget.selection.threadId,
      currentThreadPosts: posts,
      currentPostIdsBySequence: postIdsBySeq,
    );
  }

  final _streamDisplay = AiTextBuffer();
  LlmCancelToken? _cancelToken;

  LlmUsage? _lastUsage;
  LlmOutputLimitException? _summaryLimit;
  bool _retryFullSummary = false;
  LlmOutputLimitException? _qaLimit;
  bool _followupLimit = false;
  String? _errorMessage;
  bool _budgetExceeded = false;
  int _loadedPostsCount = 0;
  int _highestKnownSortKey = 0;

  // Grounded Q&A ("追问本帖") state
  final TextEditingController _qaController = TextEditingController();
  final List<ThreadQaTurn> _qaTurns = <ThreadQaTurn>[];
  Map<int, String> _qaPostIdsBySeq = const <int, String>{};
  Map<String, Post> _postIndexById = const <String, Post>{};
  bool _qaGenerating = false;
  String _qaActiveQuestion = '';
  final _qaStreamDisplay = AiTextBuffer();
  LlmCancelToken? _qaCancelToken;
  String? _focusedPostId;
  int? _focusedFloor;
  int? _copiedTurnIndex;
  bool _copiedSummary = false;
  Timer? _copyFeedbackTimer;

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

  @override
  void initState() {
    super.initState();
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
    _focusedPostId = widget.initialFocusedPostId;
    _focusedFloor = widget.initialFocusedFloor;
    if (widget.initialQuestion != null && widget.initialQuestion!.isNotEmpty) {
      _qaController.text = widget.initialQuestion!;
    }
    _mode = _defaultModeForBoard(_boardId);
    unawaited(_loadCachedAndInspectPosts());
  }

  @override
  void didUpdateWidget(covariant ThreadSummaryPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selection.threadId != widget.selection.threadId) {
      _cancelGeneration();
      _cancelQaGeneration();
      _cancelToken = null;
      _qaCancelToken = null;
      _generating = false;
      _qaGenerating = false;
      _summaryLedger = null;
      _qaLedger = null;
      _summarySkippedTools.clear();
      _qaSkippedTools.clear();
      _resolvedBoard = null;
      _mode = _defaultModeForBoard(_boardId);
      _activeTab = widget.initialTab;
      _cached = null;
      _errorMessage = null;
      _budgetExceeded = false;
      _summaryLimit = null;
      _qaLimit = null;
      _applySession(null);
      _qaPostIdsBySeq = const <int, String>{};
      _focusedPostId = widget.initialFocusedPostId;
      _focusedFloor = widget.initialFocusedFloor;
      _qaController.text = widget.initialQuestion ?? '';
      unawaited(_loadCachedAndInspectPosts());
    } else if (oldWidget.selection.boardId != widget.selection.boardId) {
      _resolvedBoard = null;
      _mode = _defaultModeForBoard(_boardId);
      unawaited(_loadCachedAndInspectPosts());
    }
  }

  @override
  void dispose() {
    _copyFeedbackTimer?.cancel();
    _updates?.cancel();
    _streamDisplay.dispose();
    _cancelToken?.cancel();
    _qaStreamDisplay.dispose();
    _qaCancelToken?.cancel();
    _qaController.dispose();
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
    final cached = await summaryStore.load(repo.siteId, threadId);
    final session = await qaStore.load(repo.siteId, threadId);
    final mode = cached?.mode ?? _mode;
    final prompt = registry.forMode(mode) == null
        ? null
        : await registry.resolveMode(mode, variables: {'board_name': board});
    final cachedPosts = await repo.loadCachedThreadPosts(threadId);
    if (!mounted ||
        version != _loadVersion ||
        threadId != widget.selection.threadId) {
      return;
    }
    setState(() {
      _applySession(session);
      _currentHash = prompt?.promptHash;
      _loadingCache = false;
      _cached = cached;
      if (cached != null &&
          ref
              .read(boardIntelligenceProvider)
              .lenses(_boardId)
              .contains(cached.mode)) {
        _mode = cached.mode;
      }
      _loadedPostsCount = cachedPosts.length;
      _highestKnownSortKey = cachedPosts.isEmpty ? 0 : cachedPosts.last.sortKey;
      _postIndexById = <String, Post>{for (final p in cachedPosts) p.id: p};
      _newQaFloors = session == null
          ? 0
          : cachedPosts
                .where((p) => p.sortKey > session.coveredUntilSortKey)
                .length;
    });
  }

  void _cancelGeneration() {
    _cancelToken?.cancel();
    _streamDisplay.clear();
  }

  void _cancelQaGeneration() {
    _qaCancelToken?.cancel();
    _qaStreamDisplay.clear();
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
    final deps = ref.read(appDependenciesProvider);
    final webConfig = _effectiveWebSearchConfig(settings);
    final provider = widget.providerBuilder != null
        ? widget.providerBuilder!(settings)
        : deps.createLlmProvider(
            settings,
            featureTag: 'thread_summary',
            webSearchConfigOverride: webConfig,
            onProtocolNegotiated: (baseUrl, model, protocol) {
              if (!mounted) return;
              unawaited(
                ref
                    .read(appSettingsProvider.notifier)
                    .recordNegotiatedProtocol(baseUrl, model, protocol),
              );
            },
          );

    if (provider == null) {
      setState(() {
        _summaryLimit = null;
        _errorMessage = '请先在设置中配置兼容 OpenAI 的模型端点与模型名';
        _budgetExceeded = false;
      });
      return;
    }

    final token = LlmCancelToken();
    _cancelToken = token;
    _summarySkippedTools.clear();

    setState(() {
      _generating = true;
      _summaryLedger = const AiStepLedgerSnapshot(
        phase: AiRunPhase.tooling,
        steps: <AiStepEntry>[],
        elapsedMs: 0,
        headline: '整理全帖楼层',
      );
      _progress = const AiStageProgress(
        stepIndex: 1,
        totalSteps: 2,
        fraction: 0,
        title: '整理全帖楼层',
        detail: '读取本地缓存',
      );
      _errorMessage = null;
      _budgetExceeded = false;
      _summaryLimit = null;
    });

    try {
      final repo = ref.read(forumRepositoryProvider);
      final (:title, :posts) = await _resolveThreadPosts(
        token,
        (p) => setState(() => _progress = p),
      );

      if (token.isCancelled) {
        if (mounted && _cancelToken == token) {
          setState(() => _generating = false);
        }
        return;
      }
      if (posts.isEmpty) {
        throw StateError('当前帖子尚无可用于总结的楼层内容');
      }

      final seqMap = <int, String>{
        for (var i = 0; i < posts.length; i++) i + 1: posts[i].id,
      };
      final service = ThreadSummaryService(
        provider: provider,
        prompts: _prompts,
        summaryStore: ref.read(summaryStoreProvider),
        usageLedger: ref.read(usageLedgerProvider),
        model: settings.llmModel.isEmpty ? 'gpt-6.1-terra' : settings.llmModel,
        budget: settings.toBudgetConfig(),
        webSearchConfig: webConfig,
        agentForum: _buildAgentContext(posts, seqMap),
      );

      final result = await service.summarize(
        siteId: repo.siteId,
        threadId: widget.selection.threadId,
        threadTitle: title,
        posts: posts,
        mode: _mode,
        forceRegenerate: forceRegenerate,
        cancelToken: token,
        boardName: _boardName,
        webSearchEnabled: webConfig.isEnabled,
        onProgress: (p) {
          if (mounted && _cancelToken == token) setState(() => _progress = p);
        },
        onStepLedger: (snapshot) {
          if (mounted && _cancelToken == token) {
            setState(() => _summaryLedger = snapshot);
          }
        },
        onToolSkipRequested: _summarySkippedTools.contains,
        onTextDelta: (delta) {
          if (mounted && !token.isCancelled) {
            if (_summaryLedger?.phase == AiRunPhase.tooling) {
              setState(
                () => _summaryLedger = AiStepLedgerSnapshot(
                  phase: AiRunPhase.streaming,
                  headline: '正在撰写脉络总结…',
                  steps: _summaryLedger?.steps ?? const <AiStepEntry>[],
                  elapsedMs: _summaryLedger?.elapsedMs ?? 0,
                ),
              );
            }
            _streamDisplay.append(delta);
          }
        },
      );

      if (!mounted || _cancelToken != token) return;
      unawaited(HapticFeedback.lightImpact());
      setState(() {
        _generating = false;

        _cached = result.summary;
        _currentHash = result.summary.promptHash;
        _lastUsage = result.usage;
        _loadedPostsCount = posts.length;
        _highestKnownSortKey = posts.last.sortKey;
      });
    } on LlmCancelledException {
      if (!mounted || _cancelToken != token) return;
      setState(() {
        _generating = false;
      });
    } on LlmOutputLimitException catch (error) {
      if (!mounted || _cancelToken != token) return;
      setState(() {
        _generating = false;
        _summaryLimit = error;
        _retryFullSummary = forceRegenerate;
      });
    } on LlmBudgetExceededException catch (error) {
      if (!mounted || _cancelToken != token) return;
      setState(() {
        _generating = false;

        _budgetExceeded = true;
        _errorMessage = error.message;
      });
    } catch (error) {
      if (!mounted || _cancelToken != token) return;
      setState(() {
        _generating = false;

        _errorMessage = token.isCancelled
            ? null
            : error is LlmException
            ? error.message
            : '生成摘要失败，请检查网络或模型配置';
      });
    } finally {
      if (mounted && _cancelToken == token) {
        _cancelToken = null;
        _streamDisplay.clear();
      }
      provider.close();
    }
  }

  Future<void> _askQuestion(
    String rawQuestion, {
    int? index,
    bool refresh = false,
  }) async {
    final question = rawQuestion.trim();
    if (question.isEmpty || _qaGenerating || _loadingCache) return;

    final settings = ref.read(appSettingsProvider);
    final deps = ref.read(appDependenciesProvider);
    final webConfig = _effectiveWebSearchConfig(settings);
    final provider = widget.providerBuilder != null
        ? widget.providerBuilder!(settings)
        : deps.createLlmProvider(
            settings,
            featureTag: 'thread_qa',
            webSearchConfigOverride: webConfig,
            onProtocolNegotiated: (baseUrl, model, protocol) {
              if (!mounted) return;
              unawaited(
                ref
                    .read(appSettingsProvider.notifier)
                    .recordNegotiatedProtocol(baseUrl, model, protocol),
              );
            },
          );

    if (provider == null) {
      setState(() {
        _qaLimit = null;
        _errorMessage = '请先在设置中配置兼容 OpenAI 的模型端点与模型名';
        _budgetExceeded = false;
      });
      return;
    }

    final token = LlmCancelToken();
    _qaCancelToken = token;
    _qaSkippedTools.clear();
    if (!refresh) _qaController.clear();
    final focusId = _focusedPostId;
    final focusFloor = _focusedFloor;

    setState(() {
      _activeTab = AiStudioTab.qa;
      _qaGenerating = true;
      _qaLimit = null;
      _qaLedger = AiStepLedgerSnapshot(
        phase: AiRunPhase.tooling,
        steps: const <AiStepEntry>[],
        elapsedMs: 0,
        headline: refresh ? '生成新一批追问' : '整理追问上下文',
      );
      _qaProgress = AiStageProgress(
        stepIndex: 1,
        totalSteps: refresh ? 1 : 2,
        fraction: 0,
        title: refresh ? '生成新一批追问' : '加载追问上下文',
        detail: refresh ? '最近 ${_qaTurns.length.clamp(0, 2)} 轮' : '读取本地缓存',
      );
      _qaActiveQuestion = question;
      _errorMessage = null;
      _budgetExceeded = false;
    });

    try {
      final repo = ref.read(forumRepositoryProvider);
      if (refresh) {
        final qaService = ThreadQaService(
          provider: provider,
          store: ref.read(threadQaStoreProvider),
          prompts: _prompts,
          usageLedger: ref.read(usageLedgerProvider),
          model: settings.llmModel.isEmpty
              ? 'gpt-6.1-terra'
              : settings.llmModel,
          budget: settings.toBudgetConfig(),
          webSearchConfig: webConfig,
        );
        final session = await qaService.refreshFollowups(
          repo.siteId,
          widget.selection.threadId,
          title: widget.selection.initialTitle ?? '',
          summary: _cached?.summaryMd ?? '',
          boardName: _boardName,
          cancelToken: token,
        );
        if (mounted && _qaCancelToken == token) {
          setState(() {
            _applySession(session);
            _qaGenerating = false;
          });
        }
        return;
      }
      final (:title, :posts) = await _resolveThreadPosts(
        token,
        (p) => setState(() => _qaProgress = p),
      );
      if (token.isCancelled) {
        if (mounted && _qaCancelToken == token) {
          setState(() => _qaGenerating = false);
        }
        return;
      }
      if (posts.isEmpty) {
        throw StateError('当前帖子尚无可用于问答的楼层内容');
      }

      final seqMap = <int, String>{
        for (var i = 0; i < posts.length; i++) i + 1: posts[i].id,
      };
      final qaService = ThreadQaService(
        provider: provider,
        store: ref.read(threadQaStoreProvider),
        prompts: _prompts,
        usageLedger: ref.read(usageLedgerProvider),
        model: settings.llmModel.isEmpty ? 'gpt-6.1-terra' : settings.llmModel,
        budget: settings.toBudgetConfig(),
        webSearchConfig: webConfig,
        agentForum: _buildAgentContext(posts, seqMap),
      );

      setState(
        () => _qaProgress = AiStageProgress(
          stepIndex: 2,
          totalSteps: 2,
          fraction: .5,
          title: '生成追问回答',
          detail: '已整理 ${posts.length} 楼',
        ),
      );
      final result = await qaService.ask(
        boardName: _boardName,
        threadId: widget.selection.threadId,
        turnIndex: index ?? _editing,
        focusedFloor: focusFloor,
        siteId: repo.siteId,
        threadTitle: title,
        posts: posts,
        question: question,
        history: List<ThreadQaTurn>.of(_qaTurns),
        focusedPostId: focusId,
        webSearchEnabled: webConfig.isEnabled,
        onStepLedger: (snapshot) {
          if (mounted && _qaCancelToken == token) {
            setState(() => _qaLedger = snapshot);
          }
        },
        onToolSkipRequested: _qaSkippedTools.contains,
        onTextDelta: (delta) {
          if (mounted && !token.isCancelled) {
            if (_qaLedger?.phase == AiRunPhase.tooling) {
              setState(
                () => _qaLedger = AiStepLedgerSnapshot(
                  phase: AiRunPhase.streaming,
                  headline: '正在撰写回答…',
                  steps: _qaLedger?.steps ?? const <AiStepEntry>[],
                  elapsedMs: _qaLedger?.elapsedMs ?? 0,
                ),
              );
            }
            _qaStreamDisplay.append(delta);
          }
        },
        cancelToken: token,
      );

      if (!mounted || _qaCancelToken != token) return;
      unawaited(HapticFeedback.lightImpact());
      setState(() {
        _qaGenerating = false;
        _qaActiveQuestion = '';
        _qaPostIdsBySeq = result.postIdsBySequence;
        _lastUsage = result.usage;
        _focusedPostId = null;
        _focusedFloor = null;
        _applySession(result.session);
      });
    } on LlmCancelledException {
      if (!mounted || _qaCancelToken != token) return;
      setState(() {
        _qaGenerating = false;
        _qaActiveQuestion = '';
      });
    } on LlmOutputLimitException catch (error) {
      if (!mounted || _qaCancelToken != token) return;
      setState(() {
        _qaGenerating = false;
        _qaActiveQuestion = '';
        _qaLimit = error;
        _followupLimit = refresh;
        if (!refresh) {
          _editing = index ?? _editing;
          _qaController.value = TextEditingValue(
            text: question,
            selection: TextSelection.collapsed(offset: question.length),
          );
        }
      });
    } on LlmBudgetExceededException catch (error) {
      if (!mounted || _qaCancelToken != token) return;
      setState(() {
        _qaGenerating = false;
        _qaActiveQuestion = '';
        _budgetExceeded = true;
        _errorMessage = error.message;
      });
    } catch (error) {
      if (!mounted || _qaCancelToken != token) return;
      setState(() {
        _qaGenerating = false;
        _qaActiveQuestion = '';
        _errorMessage = token.isCancelled
            ? null
            : error is LlmException
            ? error.message
            : '追问失败，请检查网络或模型配置';
      });
    } finally {
      if (mounted && _qaCancelToken == token) {
        _qaCancelToken = null;
        _qaStreamDisplay.clear();
      }
      provider.close();
    }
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
        _qaLimit = null;
        _applySession(null);
      });
    }
  }

  String? _resolvePostId(int seq, {required bool fromQa}) {
    final map = fromQa
        ? (_qaPostIdsBySeq.isNotEmpty
              ? _qaPostIdsBySeq
              : (_cached?.postIdsBySequence ?? const <int, String>{}))
        : (_cached?.postIdsBySequence ?? _qaPostIdsBySeq);
    return map[seq];
  }

  String? _buildCitationPreview(int seq, {required bool fromQa}) {
    final postId = _resolvePostId(seq, fromQa: fromQa);
    if (postId == null) return null;
    final post = _postIndexById[postId];
    if (post == null) return '跳转至引用楼层 [$seq]';
    final plain = post.content
        .plainText()
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final excerpt = plain.length > 72 ? '${plain.substring(0, 71)}…' : plain;
    final floorTag = post.floor != null ? '#${post.floor}' : '[$seq]';
    return '$floorTag ${post.authorName}：$excerpt';
  }

  void _handleCitationTap(int seq, {required bool fromQa}) {
    final postId = _resolvePostId(seq, fromQa: fromQa);
    if (postId == null || postId.isEmpty) return;
    widget.onLocatePost(postId);
  }

  Map<String, EditorialCitationData> _buildCitationsMap({
    required bool fromQa,
    List<AiCitationSource> extraCitations = const <AiCitationSource>[],
  }) {
    final map = <String, EditorialCitationData>{};
    final seqMap = fromQa
        ? (_qaPostIdsBySeq.isNotEmpty
              ? _qaPostIdsBySeq
              : (_cached?.postIdsBySequence ?? const <int, String>{}))
        : (_cached?.postIdsBySequence ?? _qaPostIdsBySeq);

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
        primaryActionLabel: '定位到 #$floorNum 楼',
        secondaryActionLabel: '追问此楼',
        onPrimaryAction: () => _handleCitationTap(seq, fromQa: fromQa),
        onSecondaryAction: () => setState(() {
          _activeTab = AiStudioTab.qa;
          _focusedPostId = postId;
          _focusedFloor = floorNum;
        }),
      );
    }

    for (final src in extraCitations) {
      if (src.key.isEmpty) continue;
      if (src.kind == AiCitationKind.web) {
        final url = src.url ?? '';
        map[src.key] = EditorialCitationData(
          key: src.key,
          voice: EditorialCitationVoice.web,
          code: '↗',
          contextLabel: src.label.isNotEmpty
              ? src.label
              : extractWebDomain(url),
          title: src.title.isNotEmpty ? src.title : url,
          excerpt: src.excerpt,
          meta: url,
          primaryActionLabel: '在浏览器打开 ↗',
          onPrimaryAction: url.isEmpty
              ? null
              : () => unawaited(launchExternalCitationUrl(url)),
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
      if (!mounted) return;
      ref.read(aiStudioLaunchIntentProvider.notifier).set(null);
      setState(() {
        _activeTab = intent.startInQa ? AiStudioTab.qa : AiStudioTab.summary;
        if (intent.focusedPostId != null) {
          _focusedPostId = intent.focusedPostId;
          _focusedFloor = intent.focusedFloor;
        }
        if (intent.prefilledQuestion != null &&
            intent.prefilledQuestion!.isNotEmpty) {
          _qaController.text = intent.prefilledQuestion!;
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final settings = ref.watch(appSettingsProvider);
    ref.listen(
      appSettingsProvider.select((s) => s.aiUserInterests),
      (_, _) => unawaited(_inspectPrompt()),
    );
    ref.listen(boardIntelligenceProvider, (previous, next) {
      if (!next.lenses(_boardId).contains(_mode)) {
        _cancelGeneration();
        setState(() => _mode = next.defaultLens(_boardId));
      }
    });
    final launchIntent = ref.watch(aiStudioLaunchIntentProvider);
    _consumeLaunchIntentIfMatching(launchIntent);

    final newFloorDelta =
        (_cached != null && _highestKnownSortKey > _cached!.coveredUntilSortKey)
        ? (_loadedPostsCount - _cached!.coveredPostCount).clamp(1, 9999)
        : 0;
    final lensDiffersFromCache = _cached != null && _cached!.mode != _mode;

    return ColoredBox(
      color: tokens.bgSurface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Feather-light Studio Indigo AI Header + 2-Mode Switcher
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
            decoration: BoxDecoration(
              color: tokens.accentAi.withValues(
                alpha: tokens.isDark ? 0.12 : 0.055,
              ),
              border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: 4,
                  children: <Widget>[
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          FLucideIcons.sparkles,
                          size: 15,
                          color: tokens.accentAi,
                        ),
                        const SizedBox(width: 7),
                        Text(
                          'AI STUDIO',
                          style: type.microCaps.copyWith(
                            color: tokens.accentAi,
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      alignment: WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (_activeTab == AiStudioTab.summary &&
                            _summaryLimit == null &&
                            !_generating &&
                            _cached != null)
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: EditorialButton(
                              key: const Key('ai_summary_refresh'),
                              label: lensDiffersFromCache
                                  ? '按此视角重析'
                                  : newFloorDelta > 0
                                  ? '+$newFloorDelta 新楼更新'
                                  : '重新生成',
                              icon: FLucideIcons.refreshCw,
                              compact: true,
                              variant:
                                  (lensDiffersFromCache || newFloorDelta > 0)
                                  ? EditorialButtonVariant.ai
                                  : EditorialButtonVariant.subtle,
                              onPressed: () => unawaited(
                                _generate(
                                  forceRegenerate:
                                      lensDiffersFromCache ||
                                      newFloorDelta == 0,
                                ),
                              ),
                            ),
                          ),
                        if (widget.onClose != null)
                          IconButton(
                            tooltip: '收起 AI 侧栏 (S / Esc)',
                            onPressed: widget.onClose,
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              FLucideIcons.x,
                              size: 16,
                              color: tokens.inkSecondary,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                EditorialSegmentedControl<AiStudioTab>(
                  compact: true,
                  selected: _activeTab,
                  segments: const <EditorialSegment<AiStudioTab>>[
                    EditorialSegment<AiStudioTab>(
                      value: AiStudioTab.summary,
                      label: '脉络总结',
                      icon: FLucideIcons.bookOpen,
                    ),
                    EditorialSegment<AiStudioTab>(
                      value: AiStudioTab.qa,
                      label: '追问本帖',
                      icon: FLucideIcons.messageSquare,
                    ),
                  ],
                  onChanged: (next) => setState(() => _activeTab = next),
                ),
                if (_activeTab == AiStudioTab.summary) ...<Widget>[
                  const SizedBox(height: 10),
                  // 4 Editorial Analysis Lenses (prevents consensus bias)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: <Widget>[
                        for (final mode
                            in ref
                                .watch(boardIntelligenceProvider)
                                .lenses(_boardId)) ...<Widget>[
                          _ModeChip(
                            label: _prompts.labelFor(mode),
                            selected: _mode == mode,
                            onTap: _generating
                                ? null
                                : () => setState(() => _mode = mode),
                          ),
                          const SizedBox(width: 6),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),

          // 2px AI progress hairline attached to the bottom edge of the header
          EditorialAiHairline(
            phase: _activeTab == AiStudioTab.summary
                ? (_generating
                      ? (_summaryLedger != null
                            ? mapAiRunPhase(_summaryLedger!.phase)
                            : EditorialAiProgressPhase.tooling)
                      : EditorialAiProgressPhase.idle)
                : (_qaGenerating
                      ? (_qaLedger != null
                            ? mapAiRunPhase(_qaLedger!.phase)
                            : EditorialAiProgressPhase.tooling)
                      : EditorialAiProgressPhase.idle),
            progress: _activeTab == AiStudioTab.summary
                ? _progress.fraction
                : _qaProgress.fraction,
          ),

          if (_activeTab == AiStudioTab.qa && _qaLimit != null)
            EditorialStatusBanner(
              tone: EditorialBannerTone.warn,
              message: _qaLimit!.message,
              wrapActionOnNarrow: true,
              actionLabel: _followupLimit ? '再换一批' : '调整输出上限',
              onAction: _followupLimit
                  ? () => _askQuestion('换一批', refresh: true)
                  : () => AiEngineSettingsPage.openAtOutputLimit(context),
            )
          else if (_budgetExceeded && _errorMessage != null)
            EditorialStatusBanner(
              tone: EditorialBannerTone.warn,
              message: _errorMessage!,
              actionLabel: '调整预算',
              onAction: widget.onOpenSettings,
            )
          else if (_errorMessage != null)
            EditorialStatusBanner(
              tone: EditorialBannerTone.danger,
              message: _errorMessage!,
              actionLabel: settings.isLlmConfigured ? '重试' : '去配置',
              onAction: settings.isLlmConfigured
                  ? () {
                      if (_activeTab == AiStudioTab.summary) {
                        unawaited(_generate(forceRegenerate: false));
                      } else {
                        setState(() => _errorMessage = null);
                      }
                    }
                  : widget.onOpenSettings,
            ),

          // Body: Summary Canvas OR Grounded Q&A Conversation
          Expanded(
            child: _activeTab == AiStudioTab.summary
                ? _buildSummaryBody(tokens, type, settings)
                : _buildQaBody(tokens, type, settings),
          ),

          // Footer: Summary Telemetry/Cancel OR Grounded Q&A Input Composer
          if (_activeTab == AiStudioTab.summary)
            _buildSummaryFooter(tokens, type, settings)
          else
            _buildQaComposerFooter(tokens, type, settings),
        ],
      ),
    );
  }

  Widget _buildSummaryBody(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    AppSettings settings,
  ) {
    if (_loadingCache) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Column(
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
    if (_generating) {
      return ListView(
        controller: widget.scrollController,
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          _buildLedgerCard(
            ledger: _summaryLedger,
            fallbackProgress: _progress,
            running: true,
            onStop: _cancelGeneration,
            skippedTools: _summarySkippedTools,
          ),
          const SizedBox(height: 14),
          StreamingAiMarkdown(
            buffer: _streamDisplay,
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
          ),
        ],
      );
    }
    final limit = _summaryLimit;
    if (limit != null) {
      return ListView(
        controller: widget.scrollController,
        padding: const EdgeInsets.all(16),
        children: [
          EditorialStatusBanner(
            tone: EditorialBannerTone.warn,
            message: _cached == null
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
            children: [
              EditorialButton(
                label: '重新生成',
                compact: true,
                variant: EditorialButtonVariant.ai,
                onPressed: () => _generate(forceRegenerate: _retryFullSummary),
              ),
              if (_cached != null)
                EditorialButton(
                  label: '查看已保存摘要',
                  compact: true,
                  variant: EditorialButtonVariant.subtle,
                  onPressed: () => setState(() => _summaryLimit = null),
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
            AiEditorialMarkdownView(markdown: limit.partialSummary),
          ],
        ],
      );
    }
    if (_cached != null) {
      return ListView(
        controller: widget.scrollController,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        children: <Widget>[
          if (_currentHash != null && _currentHash != _cached!.promptHash)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                child: EditorialStatusBanner(
                  tone: EditorialBannerTone.ai,
                  message: '提示词已更新，可重新生成',
                  actionLabel: '重新生成',
                  onAction: () => unawaited(_generate(forceRegenerate: true)),
                ),
              ),
            ),
          if (_cached!.auditSummary.isNotEmpty ||
              (_summaryLedger != null &&
                  _summaryLedger!.steps.isNotEmpty)) ...<Widget>[
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: EditorialLiveStepLedger(
                phase: EditorialAiProgressPhase.completed,
                headline: _cached!.auditSummary.isNotEmpty
                    ? _cached!.auditSummary
                    : (_summaryLedger?.buildReceiptSummary() ?? '已完成脉络分析'),
                receiptSummary: _cached!.auditSummary.isNotEmpty
                    ? _cached!.auditSummary
                    : (_summaryLedger?.buildReceiptSummary() ?? ''),
                steps: _summaryLedger == null
                    ? const <EditorialLiveStep>[]
                    : mapAiStepEntries(_summaryLedger!.steps),
                elapsedMs: _summaryLedger?.elapsedMs ?? 0,
                initiallyExpanded: false,
              ),
            ),
          ],
          AiEditorialMarkdownView(
            markdown: _cached!.summaryMd,
            citationsByKey: _buildCitationsMap(
              fromQa: false,
              extraCitations: _cached!.citations,
            ),
            onTapFloorCitation: (seq) => _handleCitationTap(seq, fromQa: false),
            citationPreviewBuilder: (seq) =>
                _buildCitationPreview(seq, fromQa: false),
            onTapWebCitation: (_, citation) =>
                citation?.onPrimaryAction?.call(),
          ),
          const SizedBox(height: 16),
          // Gentle bridge into grounded Q&A right at the end of summary
          DejavuSurface(
            color: tokens.bgCanvas,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: <Widget>[
                Icon(
                  FLucideIcons.messageSquare,
                  size: 14,
                  color: tokens.accentAi,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '还有细节想核对？直接追问本帖楼层',
                    style: type.uiLabel.copyWith(
                      fontSize: 12,
                      color: tokens.inkSecondary,
                    ),
                  ),
                ),
                EditorialButton(
                  label: '追问',
                  compact: true,
                  variant: EditorialButtonVariant.subtle,
                  onPressed: () => setState(() => _activeTab = AiStudioTab.qa),
                ),
              ],
            ),
          ),
        ],
      );
    }
    if (!settings.isLlmConfigured && widget.providerBuilder == null) {
      return EditorialEmptyState(
        icon: FLucideIcons.sparkles,
        title: '配置你的专属 AI 端点',
        subtitle: '支持 OpenAI、DeepSeek、Qwen、OpenRouter 与本地 Ollama，密钥仅存本地。',
        actionLabel: '前往配置模型',
        onAction: widget.onOpenSettings,
      );
    }
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: SingleChildScrollView(
          controller: widget.scrollController,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: tokens.accentAiSoft,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
                  border: Border.all(
                    color: tokens.accentAi.withValues(alpha: 0.25),
                  ),
                ),
                child: Icon(
                  FLucideIcons.sparkles,
                  size: 20,
                  color: tokens.accentAi,
                ),
              ),
              const SizedBox(height: 16),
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
              const SizedBox(height: 18),
              EditorialButton(
                label: '开始 AI 总结',
                icon: FLucideIcons.sparkles,
                variant: EditorialButtonVariant.ai,
                onPressed: () => unawaited(_generate(forceRegenerate: false)),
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
    AppSettings settings,
  ) {
    if (_qaTurns.isEmpty &&
        !settings.isLlmConfigured &&
        widget.providerBuilder == null) {
      return EditorialEmptyState(
        icon: FLucideIcons.messageSquare,
        title: '配置模型后即可追问本帖',
        subtitle: '所有回答严格基于帖子楼层内容，并附可点击 [n] 溯源芯片。',
        actionLabel: '前往配置模型',
        onAction: widget.onOpenSettings,
      );
    }

    final suggestions = ThreadQaService.suggestedQuestions(
      contributed: ref
          .watch(boardIntelligenceProvider)
          .starterQuestions(_boardId),
    );

    return ListView(
      controller: widget.scrollController,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
      children: <Widget>[
        if (_qaGenerating) ...<Widget>[
          _buildLedgerCard(
            ledger: _qaLedger,
            fallbackProgress: _qaProgress,
            running: true,
            onStop: _cancelQaGeneration,
            skippedTools: _qaSkippedTools,
          ),
          const SizedBox(height: 14),
        ],
        if (_qaTurns.isEmpty && !_qaGenerating) ...<Widget>[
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
                              style: type.uiLabel.copyWith(fontSize: 13),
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
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              child: EditorialStatusBanner(
                tone: EditorialBannerTone.ai,
                message: '帖子新增 +$_newQaFloors 楼，新追问将自动纳入最新楼层',
              ),
            ),
          ),
        if (_qaTurns.isNotEmpty && !_qaGenerating)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.semanticPositive.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(
                      DejavuThemeTokens.rPill,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        FLucideIcons.database,
                        size: 11,
                        color: tokens.semanticPositive,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '已缓存 · ${_qaTurns.length} 轮追问',
                        style: type.metaMono.copyWith(
                          fontSize: 10.5,
                          color: tokens.semanticPositive,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                EditorialButton(
                  label: '新对话',
                  icon: FLucideIcons.rotateCcw,
                  variant: EditorialButtonVariant.subtle,
                  compact: true,
                  onPressed: _clearQa,
                ),
              ],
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
              padding: const EdgeInsets.fromLTRB(13, 14, 14, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (turn.auditSummary.isNotEmpty) ...<Widget>[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: EditorialLiveStepLedger(
                        phase: EditorialAiProgressPhase.completed,
                        headline: turn.auditSummary,
                        receiptSummary: turn.auditSummary,
                        steps: const <EditorialLiveStep>[],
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
                    onTapFloorCitation: (seq) =>
                        _handleCitationTap(seq, fromQa: true),
                    citationPreviewBuilder: (seq) =>
                        _buildCitationPreview(seq, fromQa: true),
                    onTapWebCitation: (_, citation) =>
                        citation?.onPrimaryAction?.call(),
                  ),
                  if (!_qaGenerating) ...<Widget>[
                    const SizedBox(height: 10),
                    Divider(height: 1, color: tokens.borderSubtle),
                    const SizedBox(height: 6),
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
                            unawaited(HapticFeedback.selectionClick());
                            setState(() {
                              _editing = index;
                              _qaController.text = turn.question;
                            });
                          },
                        ),
                        EditorialButton(
                          label: _copiedTurnIndex == index ? '已复制' : '复制',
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
                          onPressed: () =>
                              _askQuestion(turn.question, index: index),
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
        if (_qaTurns.isNotEmpty && !_qaGenerating)
          TweenAnimationBuilder<double>(
            key: ValueKey(_session?.updatedAt),
            tween: Tween(begin: 0, end: 1),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 220),
            curve: DejavuMotion.standardCurve,
            builder: (_, opacity, child) =>
                Opacity(opacity: opacity, child: child),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          FLucideIcons.sparkles,
                          size: 12.5,
                          color: tokens.accentAi,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'AI 动态后续追问',
                          style: type.microCaps.copyWith(
                            color: tokens.accentAi,
                          ),
                        ),
                      ],
                    ),
                    EditorialButton(
                      label: '换一批',
                      variant: EditorialButtonVariant.subtle,
                      icon: FLucideIcons.refreshCw,
                      compact: true,
                      onPressed: () => _askQuestion('换一批', refresh: true),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                for (final q
                    in _session?.suggestedFollowups ??
                        const <String>[]) ...<Widget>[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: _HoverFollowupCard(
                      question: q,
                      onTap: () {
                        _editing = null;
                        unawaited(_askQuestion(q));
                      },
                      onLongPress: () {
                        unawaited(HapticFeedback.selectionClick());
                        setState(() {
                          _editing = null;
                          _qaController.text = q;
                        });
                      },
                    ),
                  ),
                ],
                if ((_session?.suggestedFollowups ?? const <String>[])
                    .isNotEmpty)
                  Text(
                    '轻点直接追问 · 长按填入输入框微调',
                    style: type.metaMono.copyWith(
                      fontSize: 10.5,
                      color: tokens.inkMuted,
                    ),
                  )
                else
                  Text(
                    '可点击右侧「换一批」获取新的追问角度',
                    style: type.metaMono.copyWith(
                      fontSize: 10.5,
                      color: tokens.inkMuted,
                    ),
                  ),
              ],
            ),
          ),
        if (_qaGenerating) ...<Widget>[
          _QaQuestionBubble(
            question: _qaActiveQuestion,
            focusedFloor: _focusedFloor,
          ),
          const SizedBox(height: 8),
          DejavuSurface(
            color: tokens.bgCanvas,
            padding: const EdgeInsets.all(14),
            child: StreamingAiMarkdown(
              buffer: _qaStreamDisplay,
              placeholder: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  EditorialPulseSkeleton(width: 140, height: 12),
                  SizedBox(height: 8),
                  EditorialPulseSkeleton(height: 12),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSummaryFooter(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    AppSettings settings,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: tokens.bgSubtle.withValues(alpha: 0.6),
        border: Border(top: BorderSide(color: tokens.borderSubtle)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: _generating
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
                      child: Text(
                        _summaryLimit != null
                            ? settings.llmModel
                            : _cached == null
                            ? (settings.llmModel.isEmpty
                                  ? '未配置模型'
                                  : settings.llmModel)
                            : '${_cached!.model} · 覆盖 ${_cached!.coveredPostCount} 楼'
                                  '${_lastUsage != null && _lastUsage!.totalTokens > 0 ? ' · ${_lastUsage!.totalTokens} tok' : ''}',
                        style: type.metaMono.copyWith(fontSize: 11),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (_summaryLimit == null && _cached != null)
                      IconButton(
                        tooltip: _copiedSummary ? '已复制摘要' : '复制摘要 Markdown',
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          unawaited(
                            Clipboard.setData(
                              ClipboardData(text: _cached!.summaryMd),
                            ),
                          );
                          unawaited(HapticFeedback.lightImpact());
                          _markCopied(summary: true);
                        },
                        icon: Icon(
                          _copiedSummary
                              ? FLucideIcons.check
                              : FLucideIcons.copy,
                          size: 14,
                          color: _copiedSummary
                              ? tokens.semanticPositive
                              : tokens.inkSecondary,
                        ),
                      ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildQaComposerFooter(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    AppSettings settings,
  ) {
    final canAsk =
        !_qaGenerating &&
        !_loadingCache &&
        (settings.isLlmConfigured || widget.providerBuilder != null);

    return Container(
      decoration: BoxDecoration(
        color: tokens.bgSubtle.withValues(alpha: 0.6),
        border: Border(top: BorderSide(color: tokens.borderSubtle)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (_editing != null && !_qaGenerating) ...<Widget>[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.accentAiSoft,
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                    border: Border.all(
                      color: tokens.accentAi.withValues(alpha: 0.28),
                    ),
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
              if (_focusedPostId != null) ...<Widget>[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.accentAiSoft,
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rPill,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            _focusedFloor != null
                                ? '聚焦 #$_focusedFloor 楼'
                                : '聚焦选中楼层',
                            style: type.metaMono.copyWith(
                              fontSize: 10.5,
                              color: tokens.accentAi,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 4),
                          GestureDetector(
                            onTap: () => setState(() {
                              _focusedPostId = null;
                              _focusedFloor = null;
                            }),
                            child: Icon(
                              FLucideIcons.x,
                              size: 12,
                              color: tokens.accentAi,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
              ],
              Row(
                children: <Widget>[
                  EditorialWebSearchTogglePill(
                    key: const Key('ai_qa_web_search_toggle'),
                    enabled: _isSessionWebSearchOn(settings),
                    compact: true,
                    tooltip: describeActiveWebSearchEngine(
                      baseUrl: settings.llmBaseUrl,
                      config: _effectiveWebSearchConfig(settings),
                    ),
                    onToggle: () {
                      unawaited(HapticFeedback.selectionClick());
                      setState(() {
                        _sessionWebSearchOverride = !_isSessionWebSearchOn(
                          settings,
                        );
                      });
                    },
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TextField(
                      key: const Key('ai_qa_input'),
                      controller: _qaController,
                      enabled: canAsk,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (value) => unawaited(_askQuestion(value)),
                      style: type.uiLabel.copyWith(fontSize: 13.5),
                      decoration: InputDecoration(
                        hintText: _editing == null
                            ? '追问本帖任意细节（附 [n] 溯源）…'
                            : '编辑第 ${_editing! + 1} 轮问题',
                        hintStyle: TextStyle(
                          color: tokens.inkMuted,
                          fontSize: 12.5,
                        ),
                        filled: true,
                        fillColor: tokens.bgSurface,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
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
                            width: 1.3,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (_qaGenerating)
                    EditorialButton(
                      key: const Key('ai_qa_cancel'),
                      label: '停止',
                      icon: FLucideIcons.square,
                      compact: true,
                      variant: EditorialButtonVariant.subtle,
                      onPressed: _cancelQaGeneration,
                    )
                  else
                    TactilePress(
                      enabled: canAsk,
                      child: Material(
                        color: canAsk ? tokens.accentAi : tokens.bgSubtle,
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rPill,
                        ),
                        child: InkWell(
                          key: const Key('ai_qa_send'),
                          onTap: canAsk
                              ? () =>
                                    unawaited(_askQuestion(_qaController.text))
                              : null,
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rPill,
                          ),
                          child: SizedBox(
                            width: 34,
                            height: 34,
                            child: Icon(
                              FLucideIcons.arrowUp,
                              size: 16,
                              color: canAsk
                                  ? tokens.inkOnAccent
                                  : tokens.inkMuted,
                            ),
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
}

class _QaQuestionBubble extends StatelessWidget {
  const _QaQuestionBubble({required this.question, this.focusedFloor});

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
          border: Border.all(color: tokens.accentAi.withValues(alpha: 0.28)),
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

class _ModeChip extends StatelessWidget {
  const _ModeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return TactilePress(
      enabled: onTap != null,
      child: InkWell(
        onTap: onTap == null
            ? null
            : () {
                unawaited(HapticFeedback.selectionClick());
                onTap!();
              },
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
        child: AnimatedContainer(
          duration: DejavuMotion.micro(context),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: selected
                ? tokens.accentAi.withValues(alpha: 0.14)
                : tokens.bgSurface,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
            border: Border.all(
              color: selected
                  ? tokens.accentAi.withValues(alpha: 0.35)
                  : tokens.borderSubtle,
            ),
          ),
          child: Text(
            label,
            style: type.uiLabel.copyWith(
              fontSize: 11.5,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? tokens.accentAi : tokens.inkSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _HoverFollowupCard extends StatefulWidget {
  const _HoverFollowupCard({
    required this.question,
    required this.onTap,
    required this.onLongPress,
  });

  final String question;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  State<_HoverFollowupCard> createState() => _HoverFollowupCardState();
}

class _HoverFollowupCardState extends State<_HoverFollowupCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: TactilePress(
        child: DejavuSurface(
          color: _hovered
              ? Color.alphaBlend(
                  tokens.accentAi.withValues(
                    alpha: tokens.isDark ? 0.10 : 0.04,
                  ),
                  tokens.bgCanvas,
                )
              : tokens.bgCanvas,
          borderColor: _hovered
              ? tokens.accentAi.withValues(alpha: 0.48)
              : tokens.accentAi.withValues(alpha: 0.22),
          child: InkWell(
            hoverColor: Colors.transparent,
            splashColor: tokens.accentAi.withValues(alpha: 0.12),
            onLongPress: widget.onLongPress,
            onTap: widget.onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: <Widget>[
                  Icon(FLucideIcons.sparkles, size: 13, color: tokens.accentAi),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.question,
                      style: type.uiLabel.copyWith(fontSize: 12.5, height: 1.4),
                    ),
                  ),
                  const SizedBox(width: 6),
                  AnimatedSlide(
                    offset: _hovered && !reduce
                        ? const Offset(0.14, -0.14)
                        : Offset.zero,
                    duration: DejavuMotion.micro(context),
                    curve: DejavuMotion.microCurve,
                    child: Icon(
                      FLucideIcons.arrowUpRight,
                      size: 13.5,
                      color: _hovered ? tokens.accentAi : tokens.inkMuted,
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
