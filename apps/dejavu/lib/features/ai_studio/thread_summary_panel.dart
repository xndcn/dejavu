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
import 'markdown_editorial_view.dart';

typedef LlmProviderBuilder = LlmProvider? Function(AppSettings settings);

enum AiStudioTab { summary, qa }

String summaryModeLabel(SummaryMode mode) => switch (mode) {
  SummaryMode.standard => '综合脉络',
  SummaryMode.debate => '争议与正反方',
  SummaryMode.takeaways => '干货清单',
  SummaryMode.trade => '买卖验机估价',
};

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
  bool _loadingCache = true;
  bool _generating = false;
  String _stageText = '';
  String _streamDisplay = '';
  final StringBuffer _pendingBuffer = StringBuffer();
  Timer? _flushTimer;
  LlmCancelToken? _cancelToken;

  LlmUsage? _lastUsage;
  Set<SummaryNotice> _notices = const <SummaryNotice>{};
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
  String _qaStreamDisplay = '';
  final StringBuffer _qaPendingBuffer = StringBuffer();
  Timer? _qaFlushTimer;
  LlmCancelToken? _qaCancelToken;
  String? _focusedPostId;
  int? _focusedFloor;

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTab;
    _focusedPostId = widget.initialFocusedPostId;
    _focusedFloor = widget.initialFocusedFloor;
    if (widget.initialQuestion != null && widget.initialQuestion!.isNotEmpty) {
      _qaController.text = widget.initialQuestion!;
    }
    _mode = _defaultModeForBoard(widget.selection.boardId);
    unawaited(_loadCachedAndInspectPosts());
  }

  @override
  void didUpdateWidget(covariant ThreadSummaryPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selection.threadId != widget.selection.threadId) {
      _cancelGeneration();
      _cancelQaGeneration();
      _mode = _defaultModeForBoard(widget.selection.boardId);
      _activeTab = widget.initialTab;
      _cached = null;
      _streamDisplay = '';
      _errorMessage = null;
      _budgetExceeded = false;
      _notices = const <SummaryNotice>{};
      _qaTurns.clear();
      _qaPostIdsBySeq = const <int, String>{};
      _qaStreamDisplay = '';
      _focusedPostId = widget.initialFocusedPostId;
      _focusedFloor = widget.initialFocusedFloor;
      _qaController.text = widget.initialQuestion ?? '';
      unawaited(_loadCachedAndInspectPosts());
    }
  }

  @override
  void dispose() {
    _flushTimer?.cancel();
    _cancelToken?.cancel();
    _qaFlushTimer?.cancel();
    _qaCancelToken?.cancel();
    _qaController.dispose();
    super.dispose();
  }

  SummaryMode _defaultModeForBoard(String? boardId) {
    return (boardId == '6' || boardId == '63')
        ? SummaryMode.trade
        : SummaryMode.standard;
  }

  Future<void> _loadCachedAndInspectPosts() async {
    setState(() => _loadingCache = true);
    final repo = ref.read(forumRepositoryProvider);
    final summaryStore = ref.read(summaryStoreProvider);
    final cached = await summaryStore.load(
      repo.siteId,
      widget.selection.threadId,
    );
    final cachedPosts = await repo.loadCachedThreadPosts(
      widget.selection.threadId,
    );
    if (!mounted) return;
    setState(() {
      _loadingCache = false;
      _cached = cached;
      if (cached != null) _mode = cached.mode;
      _loadedPostsCount = cachedPosts.length;
      _highestKnownSortKey = cachedPosts.isEmpty ? 0 : cachedPosts.last.sortKey;
      _postIndexById = <String, Post>{for (final p in cachedPosts) p.id: p};
    });
  }

  void _enqueueDelta(String delta) {
    _pendingBuffer.write(delta);
    _flushTimer ??= Timer(const Duration(milliseconds: 40), () {
      _flushTimer = null;
      if (!mounted || _pendingBuffer.isEmpty) return;
      final chunk = _pendingBuffer.toString();
      _pendingBuffer.clear();
      setState(() => _streamDisplay += chunk);
    });
  }

  void _flushDeltaImmediately() {
    _flushTimer?.cancel();
    _flushTimer = null;
    if (_pendingBuffer.isNotEmpty) {
      final chunk = _pendingBuffer.toString();
      _pendingBuffer.clear();
      _streamDisplay += chunk;
    }
  }

  void _cancelGeneration() {
    _cancelToken?.cancel();
    _cancelToken = null;
    _flushTimer?.cancel();
    _flushTimer = null;
    _pendingBuffer.clear();
  }

  void _enqueueQaDelta(String delta) {
    _qaPendingBuffer.write(delta);
    _qaFlushTimer ??= Timer(const Duration(milliseconds: 40), () {
      _qaFlushTimer = null;
      if (!mounted || _qaPendingBuffer.isEmpty) return;
      final chunk = _qaPendingBuffer.toString();
      _qaPendingBuffer.clear();
      setState(() => _qaStreamDisplay += chunk);
    });
  }

  void _cancelQaGeneration() {
    _qaCancelToken?.cancel();
    _qaCancelToken = null;
    _qaFlushTimer?.cancel();
    _qaFlushTimer = null;
    _qaPendingBuffer.clear();
  }

  Future<({String title, List<Post> posts})> _resolveThreadPosts() async {
    final readerHandle = ref.read(readerKeyboardHandleProvider);
    final repo = ref.read(forumRepositoryProvider);
    String title = widget.selection.initialTitle ?? '未命名帖子';
    List<Post> posts;

    if (readerHandle.loadAllPosts != null) {
      final loaded = await readerHandle.loadAllPosts!();
      title = loaded.title;
      posts = loaded.posts.where((p) => !p.isDeleted).toList();
    } else {
      posts = await repo.loadCachedThreadPosts(widget.selection.threadId);
    }

    if (mounted && posts.isNotEmpty) {
      _postIndexById = <String, Post>{for (final p in posts) p.id: p};
    }
    return (title: title, posts: posts);
  }

  Future<void> _generate({required bool forceRegenerate}) async {
    final settings = ref.read(appSettingsProvider);
    final deps = ref.read(appDependenciesProvider);
    final provider = widget.providerBuilder != null
        ? widget.providerBuilder!(settings)
        : deps.createLlmProvider(settings);

    if (provider == null) {
      setState(() {
        _errorMessage = '请先在设置中配置兼容 OpenAI 的模型端点与模型名';
        _budgetExceeded = false;
      });
      return;
    }

    final token = LlmCancelToken();
    _cancelToken = token;
    _pendingBuffer.clear();

    setState(() {
      _generating = true;
      _stageText = '正在整理全帖楼层…';
      _streamDisplay = '';
      _errorMessage = null;
      _budgetExceeded = false;
      _notices = const <SummaryNotice>{};
    });

    try {
      final repo = ref.read(forumRepositoryProvider);
      final (:title, :posts) = await _resolveThreadPosts();

      if (token.isCancelled) {
        if (mounted) setState(() => _generating = false);
        return;
      }
      if (posts.isEmpty) {
        throw StateError('当前帖子尚无可用于总结的楼层内容');
      }

      final service = ThreadSummaryService(
        provider: provider,
        summaryStore: ref.read(summaryStoreProvider),
        usageLedger: ref.read(usageLedgerProvider),
        model: settings.llmModel.isEmpty ? 'gpt-6.1-terra' : settings.llmModel,
        budget: settings.toBudgetConfig(),
      );

      final result = await service.summarize(
        siteId: repo.siteId,
        threadId: widget.selection.threadId,
        threadTitle: title,
        posts: posts,
        mode: _mode,
        forceRegenerate: forceRegenerate,
        cancelToken: token,
        onStageChange: (stage) {
          if (mounted) setState(() => _stageText = stage);
        },
        onTextDelta: _enqueueDelta,
      );

      _flushDeltaImmediately();
      if (!mounted) return;
      unawaited(HapticFeedback.lightImpact());
      setState(() {
        _generating = false;
        _stageText = '';
        _cached = result.summary;
        _streamDisplay = '';
        _lastUsage = result.usage;
        _notices = result.notices;
        _loadedPostsCount = posts.length;
        _highestKnownSortKey = posts.last.sortKey;
      });
    } on LlmCancelledException {
      if (!mounted) return;
      setState(() {
        _generating = false;
        _stageText = '';
        _streamDisplay = '';
      });
    } on LlmBudgetExceededException catch (error) {
      if (!mounted) return;
      setState(() {
        _generating = false;
        _stageText = '';
        _streamDisplay = '';
        _budgetExceeded = true;
        _errorMessage = error.message;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _generating = false;
        _stageText = '';
        _streamDisplay = '';
        _errorMessage = error is LlmException
            ? error.message
            : '生成摘要失败，请检查网络或模型配置';
      });
    } finally {
      _cancelToken = null;
      provider.close();
    }
  }

  Future<void> _askQuestion(String rawQuestion) async {
    final question = rawQuestion.trim();
    if (question.isEmpty || _qaGenerating) return;

    final settings = ref.read(appSettingsProvider);
    final deps = ref.read(appDependenciesProvider);
    final provider = widget.providerBuilder != null
        ? widget.providerBuilder!(settings)
        : deps.createLlmProvider(settings);

    if (provider == null) {
      setState(() {
        _errorMessage = '请先在设置中配置兼容 OpenAI 的模型端点与模型名';
        _budgetExceeded = false;
      });
      return;
    }

    final token = LlmCancelToken();
    _qaCancelToken = token;
    _qaPendingBuffer.clear();
    _qaController.clear();
    final focusId = _focusedPostId;
    final focusFloor = _focusedFloor;

    setState(() {
      _activeTab = AiStudioTab.qa;
      _qaGenerating = true;
      _qaActiveQuestion = question;
      _qaStreamDisplay = '';
      _errorMessage = null;
      _budgetExceeded = false;
    });

    try {
      final repo = ref.read(forumRepositoryProvider);
      final (:title, :posts) = await _resolveThreadPosts();
      if (token.isCancelled) {
        if (mounted) setState(() => _qaGenerating = false);
        return;
      }
      if (posts.isEmpty) {
        throw StateError('当前帖子尚无可用于问答的楼层内容');
      }

      final qaService = ThreadQaService(
        provider: provider,
        usageLedger: ref.read(usageLedgerProvider),
        model: settings.llmModel.isEmpty ? 'gpt-6.1-terra' : settings.llmModel,
        budget: settings.toBudgetConfig(),
      );

      final result = await qaService.ask(
        siteId: repo.siteId,
        threadTitle: title,
        posts: posts,
        question: question,
        history: List<ThreadQaTurn>.of(_qaTurns),
        focusedPostId: focusId,
        onTextDelta: _enqueueQaDelta,
        cancelToken: token,
      );

      _qaFlushTimer?.cancel();
      _qaFlushTimer = null;
      _qaPendingBuffer.clear();

      if (!mounted) return;
      unawaited(HapticFeedback.lightImpact());
      setState(() {
        _qaGenerating = false;
        _qaStreamDisplay = '';
        _qaActiveQuestion = '';
        _qaPostIdsBySeq = result.postIdsBySequence;
        _lastUsage = result.usage;
        _focusedPostId = null;
        _focusedFloor = null;
        _qaTurns.add(
          ThreadQaTurn(
            question: question,
            answer: result.answer,
            usage: result.usage,
            focusedFloor: focusFloor,
          ),
        );
      });
    } on LlmCancelledException {
      if (!mounted) return;
      setState(() {
        _qaGenerating = false;
        _qaStreamDisplay = '';
        _qaActiveQuestion = '';
      });
    } on LlmBudgetExceededException catch (error) {
      if (!mounted) return;
      setState(() {
        _qaGenerating = false;
        _qaStreamDisplay = '';
        _qaActiveQuestion = '';
        _budgetExceeded = true;
        _errorMessage = error.message;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _qaGenerating = false;
        _qaStreamDisplay = '';
        _qaActiveQuestion = '';
        _errorMessage = error is LlmException
            ? error.message
            : '追问失败，请检查网络或模型配置';
      });
    } finally {
      _qaCancelToken = null;
      provider.close();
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
              border: Border(bottom: BorderSide(color: tokens.borderHairline)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(
                      FLucideIcons.sparkles,
                      size: 15,
                      color: tokens.accentAi,
                    ),
                    const SizedBox(width: 7),
                    Text(
                      'AI STUDIO',
                      style: type.microCaps.copyWith(color: tokens.accentAi),
                    ),
                    const Spacer(),
                    if (_activeTab == AiStudioTab.summary &&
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
                          variant: (lensDiffersFromCache || newFloorDelta > 0)
                              ? EditorialButtonVariant.ai
                              : EditorialButtonVariant.subtle,
                          onPressed: () => unawaited(
                            _generate(
                              forceRegenerate:
                                  lensDiffersFromCache || newFloorDelta == 0,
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
                        for (final mode in SummaryMode.values) ...<Widget>[
                          _ModeChip(
                            label: summaryModeLabel(mode),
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

          if (_budgetExceeded && _errorMessage != null)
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
          if (_stageText.isNotEmpty) ...<Widget>[
            Text(
              _stageText,
              style: type.metaMono.copyWith(color: tokens.accentAi),
            ),
            const SizedBox(height: 12),
          ],
          if (_streamDisplay.isNotEmpty)
            AiEditorialMarkdownView(markdown: _streamDisplay, isStreaming: true)
          else
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                EditorialPulseSkeleton(width: 120, height: 14),
                SizedBox(height: 10),
                EditorialPulseSkeleton(height: 12),
                SizedBox(height: 8),
                EditorialPulseSkeleton(width: 240, height: 12),
              ],
            ),
        ],
      );
    }
    if (_cached != null) {
      return ListView(
        controller: widget.scrollController,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        children: <Widget>[
          if (_notices.contains(SummaryNotice.truncated))
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: EditorialStatusBanner(
                tone: EditorialBannerTone.warn,
                message: '输出因长度上限略作截断，可在设置中调高最大输出 Token。',
              ),
            ),
          AiEditorialMarkdownView(
            markdown: _cached!.summaryMd,
            onTapFloorCitation: (seq) => _handleCitationTap(seq, fromQa: false),
            citationPreviewBuilder: (seq) =>
                _buildCitationPreview(seq, fromQa: false),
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
        child: Padding(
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
                '按「${summaryModeLabel(_mode)}」视角分析全楼层，生成带 [n] 精准溯源的出版级笔记。',
                style: type.quoteBody.copyWith(color: tokens.inkTertiary),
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
    if (!settings.isLlmConfigured && widget.providerBuilder == null) {
      return EditorialEmptyState(
        icon: FLucideIcons.messageSquare,
        title: '配置模型后即可追问本帖',
        subtitle: '所有回答严格基于帖子楼层内容，并附可点击 [n] 溯源芯片。',
        actionLabel: '前往配置模型',
        onAction: widget.onOpenSettings,
      );
    }

    final suggestions = ThreadQaService.suggestedQuestions(
      boardId: widget.selection.boardId ?? '2',
    );

    return ListView(
      controller: widget.scrollController,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
      children: <Widget>[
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
                            color: tokens.inkTertiary,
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
        for (final turn in _qaTurns) ...<Widget>[
          _QaQuestionBubble(
            question: turn.question,
            focusedFloor: turn.focusedFloor,
          ),
          const SizedBox(height: 8),
          DejavuSurface(
            color: tokens.bgCanvas,
            padding: const EdgeInsets.all(14),
            child: AiEditorialMarkdownView(
              markdown: turn.answer,
              onTapFloorCitation: (seq) =>
                  _handleCitationTap(seq, fromQa: true),
              citationPreviewBuilder: (seq) =>
                  _buildCitationPreview(seq, fromQa: true),
            ),
          ),
          const SizedBox(height: 14),
        ],
        if (_qaGenerating) ...<Widget>[
          _QaQuestionBubble(
            question: _qaActiveQuestion,
            focusedFloor: _focusedFloor,
          ),
          const SizedBox(height: 8),
          DejavuSurface(
            color: tokens.bgCanvas,
            padding: const EdgeInsets.all(14),
            child: _qaStreamDisplay.isNotEmpty
                ? AiEditorialMarkdownView(
                    markdown: _qaStreamDisplay,
                    isStreaming: true,
                  )
                : const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      EditorialPulseSkeleton(width: 140, height: 12),
                      SizedBox(height: 8),
                      EditorialPulseSkeleton(height: 12),
                    ],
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
        border: Border(top: BorderSide(color: tokens.borderHairline)),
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
                        _cached == null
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
                    if (_cached != null)
                      IconButton(
                        tooltip: '复制摘要 Markdown',
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          unawaited(
                            Clipboard.setData(
                              ClipboardData(text: _cached!.summaryMd),
                            ),
                          );
                          unawaited(HapticFeedback.lightImpact());
                        },
                        icon: Icon(
                          FLucideIcons.copy,
                          size: 14,
                          color: tokens.inkSecondary,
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
        (settings.isLlmConfigured || widget.providerBuilder != null);

    return Container(
      decoration: BoxDecoration(
        color: tokens.bgSubtle.withValues(alpha: 0.6),
        border: Border(top: BorderSide(color: tokens.borderHairline)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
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
                              Icons.close,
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
                  Expanded(
                    child: TextField(
                      key: const Key('ai_qa_input'),
                      controller: _qaController,
                      enabled: canAsk,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (value) => unawaited(_askQuestion(value)),
                      style: type.uiLabel.copyWith(fontSize: 13.5),
                      decoration: InputDecoration(
                        hintText: '追问本帖任意细节（附 [n] 溯源）…',
                        hintStyle: TextStyle(
                          color: tokens.inkTertiary,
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
                          borderSide: BorderSide(color: tokens.borderHairline),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rPill,
                          ),
                          borderSide: BorderSide(color: tokens.borderHairline),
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
                        color: canAsk ? tokens.accentAiFilled : tokens.bgSubtle,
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
                          child: const SizedBox(
                            width: 34,
                            height: 34,
                            child: Icon(
                              FLucideIcons.arrowUp,
                              size: 16,
                              color: Color(0xFFFCFBF8),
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
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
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
                  : tokens.borderHairline,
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
