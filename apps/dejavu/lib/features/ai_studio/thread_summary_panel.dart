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

/// Dockable 3rd-pane (desktop) & 3-detent draggable sheet (mobile) AI Summary Studio.
/// - 40ms frame-coalesced streaming buffer (zero-jank ~25Hz incremental commits)
/// - Mid-stream Cancel preserving previous cached summary
/// - Discovery Standard vs Buy & Sell Trade mode switch
/// - Incremental `+X 新楼可更新` pill & clickable `[n]` floor citation chips
class ThreadSummaryPanel extends ConsumerStatefulWidget {
  const ThreadSummaryPanel({
    required this.selection,
    required this.onLocatePost,
    required this.onOpenSettings,
    super.key,
    this.onClose,
    this.scrollController,
    this.providerBuilder,
  });

  final ThreadSelection selection;
  final ValueChanged<String> onLocatePost;
  final VoidCallback onOpenSettings;
  final VoidCallback? onClose;
  final ScrollController? scrollController;
  final LlmProviderBuilder? providerBuilder;

  @override
  ConsumerState<ThreadSummaryPanel> createState() => _ThreadSummaryPanelState();
}

class _ThreadSummaryPanelState extends ConsumerState<ThreadSummaryPanel> {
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

  @override
  void initState() {
    super.initState();
    _mode = _defaultModeForBoard(widget.selection.boardId);
    unawaited(_loadCachedAndInspectPosts());
  }

  @override
  void didUpdateWidget(covariant ThreadSummaryPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selection.threadId != widget.selection.threadId) {
      _cancelGeneration();
      _mode = _defaultModeForBoard(widget.selection.boardId);
      _cached = null;
      _streamDisplay = '';
      _errorMessage = null;
      _budgetExceeded = false;
      _notices = const <SummaryNotice>{};
      unawaited(_loadCachedAndInspectPosts());
    }
  }

  @override
  void dispose() {
    _flushTimer?.cancel();
    _cancelToken?.cancel();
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
      // Preserve previous cached summary cleanly without corruption.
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

  void _handleCitationTap(int seq) {
    final postId = _cached?.postIdsBySequence[seq];
    if (postId == null || postId.isEmpty) return;
    widget.onLocatePost(postId);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final settings = ref.watch(appSettingsProvider);

    final newFloorDelta =
        (_cached != null && _highestKnownSortKey > _cached!.coveredUntilSortKey)
        ? (_loadedPostsCount - _cached!.coveredPostCount).clamp(1, 9999)
        : 0;

    return ColoredBox(
      color: tokens.bgSurface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Studio Indigo AI Header (feather-light editorial tint)
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 10, 10),
            decoration: BoxDecoration(
              color: tokens.accentAi.withValues(
                alpha: tokens.isDark ? 0.12 : 0.055,
              ),
              border: Border(bottom: BorderSide(color: tokens.borderHairline)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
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
                      'AI STUDIO · 单帖脉络总结',
                      style: type.microCaps.copyWith(color: tokens.accentAi),
                    ),
                    const Spacer(),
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
                const SizedBox(height: 8),
                // Mode toggle: Discovery Standard vs Buy & Sell Trade
                Row(
                  children: <Widget>[
                    _ModeChip(
                      label: '标准讨论',
                      selected: _mode == SummaryMode.standard,
                      onTap: _generating
                          ? null
                          : () => setState(() => _mode = SummaryMode.standard),
                    ),
                    const SizedBox(width: 6),
                    _ModeChip(
                      label: '买卖评估',
                      selected: _mode == SummaryMode.trade,
                      onTap: _generating
                          ? null
                          : () => setState(() => _mode = SummaryMode.trade),
                    ),
                    const Spacer(),
                    if (!_generating && _cached != null)
                      EditorialButton(
                        key: const Key('ai_summary_refresh'),
                        label: newFloorDelta > 0
                            ? '+$newFloorDelta 新楼更新'
                            : '重新生成',
                        icon: FLucideIcons.refreshCw,
                        compact: true,
                        variant: newFloorDelta > 0
                            ? EditorialButtonVariant.ai
                            : EditorialButtonVariant.subtle,
                        onPressed: () => unawaited(
                          _generate(forceRegenerate: newFloorDelta == 0),
                        ),
                      ),
                  ],
                ),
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
                  ? () => unawaited(_generate(forceRegenerate: false))
                  : widget.onOpenSettings,
            ),

          // Body
          Expanded(
            child: _loadingCache
                ? const Padding(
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
                  )
                : _generating
                ? ListView(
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
                        AiEditorialMarkdownView(
                          markdown: _streamDisplay,
                          isStreaming: true,
                        )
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
                  )
                : _cached != null
                ? ListView(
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
                        onTapFloorCitation: _handleCitationTap,
                      ),
                    ],
                  )
                : (!settings.isLlmConfigured && widget.providerBuilder == null)
                ? EditorialEmptyState(
                    icon: FLucideIcons.sparkles,
                    title: '配置你的专属 AI 端点',
                    subtitle:
                        '支持 OpenAI、DeepSeek、Qwen、OpenRouter 与本地 Ollama，密钥仅存本地。',
                    actionLabel: '前往配置模型',
                    onAction: widget.onOpenSettings,
                  )
                : Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 340),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 28,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Container(
                              width: 46,
                              height: 46,
                              decoration: BoxDecoration(
                                color: tokens.accentAiSoft,
                                borderRadius: BorderRadius.circular(
                                  DejavuThemeTokens.rMd,
                                ),
                                border: Border.all(
                                  color: tokens.accentAi.withValues(
                                    alpha: 0.25,
                                  ),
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
                              '自动压缩全楼层正文与引用，生成可点击 [n] 精准跳楼的结构化笔记。',
                              style: type.quoteBody.copyWith(
                                color: tokens.inkTertiary,
                              ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 18),
                            EditorialButton(
                              label: '开始 AI 总结',
                              icon: FLucideIcons.sparkles,
                              variant: EditorialButtonVariant.ai,
                              onPressed: () =>
                                  unawaited(_generate(forceRegenerate: false)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
          ),

          // Footer: Cancel during streaming OR telemetry bar when idle (SafeArea protected)
          Container(
            decoration: BoxDecoration(
              color: tokens.bgSubtle.withValues(alpha: 0.6),
              border: Border(top: BorderSide(color: tokens.borderHairline)),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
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
          ),
        ],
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
