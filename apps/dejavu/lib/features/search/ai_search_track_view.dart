import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

import '../reader/image_reading_widgets.dart';
import '../reader/thread_peek_sheet.dart';
import '../../core/ai_task_orchestrator.dart';
import '../../core/forum_link_router.dart';
import '../../core/providers.dart';
import '../../core/settings_state.dart';
import '../ai_studio/ai_studio_ui_bridge.dart';
import '../ai_studio/intelligence_hub_widgets.dart';
import '../ai_studio/markdown_editorial_view.dart';
import '../ai_studio/streaming_markdown.dart';
import '../settings/settings_subpages.dart' show AiEngineSettingsPage;

final _floorExcerptProvider = FutureProvider.autoDispose
    .family<String, (String, int)>((ref, target) {
      return ref
          .watch(forumRepositoryProvider)
          .cachedFloorExcerpt(target.$1, target.$2);
    });

/// Micro-plan A3 AI Search body + subbar + docked evidence + dual-row composer
/// mounted inside [UnifiedSearchSurface] when the center `AI 搜索` track is
/// active.
///
/// Design & optical invariants:
/// - Zero double-input ambiguity: top keyword bar collapses to a compact
///   session header; all initial queries and multi-turn follow-ups live in the
///   bottom dual-row auto-growing editorial composer dock with M1
///   [AiEffortSplitSendButton].
/// - Default `includeRemoteForum == false` (persisted via `AppSettings`):
///   removes `forum_sync` (on-demand image downloads remain available) and offers one-tap upgrade to remote verification at the
///   foot of local-only answers.
/// - Single source of truth for web search: never renders an independent web
///   toggle; reads `settings.toWebSearchConfig()` and shows only a subtle
///   read-only status badge on wider viewports.
/// - Full [AiTaskOrchestrator] background continuation: closing the search
///   modal or opening a cited thread NEVER cancels a running AI search task.
class AiSearchTrackView extends ConsumerStatefulWidget {
  const AiSearchTrackView({
    required this.draftController,
    required this.draftFocus,
    required this.activeSession,
    required this.history,
    required this.includeRemote,
    required this.onToggleIncludeRemote,
    required this.onSelectHistorySession,
    required this.onDeleteHistorySession,
    required this.onClearHistory,
    required this.onNewSession,
    required this.onOpenThread,
    required this.onDismissSurface,
    required this.onUpdateDockedCitation,
    required this.dockedCitation,
    this.scopedBoardIds,
    this.sourcesDrawerOpen = false,
    this.onToggleSourcesDrawer,
    this.externalNotice,
    this.onDismissExternalNotice,
    this.isDialog = false,
    this.providerBuilder,
    super.key,
  });

  final TextEditingController draftController;
  final FocusNode draftFocus;
  final LivingArtifact? activeSession;
  final List<LivingArtifact> history;
  final bool includeRemote;
  final ValueChanged<bool> onToggleIncludeRemote;
  final ValueChanged<LivingArtifact> onSelectHistorySession;
  final ValueChanged<LivingArtifact> onDeleteHistorySession;
  final VoidCallback onClearHistory;
  final VoidCallback onNewSession;
  final ValueChanged<ThreadSelection> onOpenThread;
  final VoidCallback onDismissSurface;
  final ValueChanged<EditorialCitationData?> onUpdateDockedCitation;
  final EditorialCitationData? dockedCitation;
  final List<String>? scopedBoardIds;
  final bool sourcesDrawerOpen;
  final ValueChanged<bool>? onToggleSourcesDrawer;
  final String? externalNotice;
  final VoidCallback? onDismissExternalNotice;
  final bool isDialog;
  final LlmProviderBuilder? providerBuilder;

  @override
  ConsumerState<AiSearchTrackView> createState() => _AiSearchTrackViewState();
}

class _AiSearchTrackViewState extends ConsumerState<AiSearchTrackView> {
  final ScrollController _scrollCtrl = ScrollController();
  final GlobalKey _historyBtnKey = GlobalKey();
  final Map<String, bool> _turnLedgerExpanded = <String, bool>{};
  LlmReasoningEffort? _effortOverride;
  String? _localNotice;

  static final RegExp _citedKeyRegex = RegExp(
    r'\[(?:(T\d+)(?:#\d+楼?)?|(P\d+|W\d+))\]',
  );

  static final _floorKey = RegExp(r'^(T[0-9]+)#([0-9]+)$');

  // A thread-level source may be an excerpt of a different reply. Keep the
  // action available while the selected floor loads, without quoting it.
  String? _floorExcerpt(EditorialCitationData citation) {
    final match = _floorKey.firstMatch(citation.key);
    if (match == null) return null;
    final tid = widget.activeSession?.payload.sources
        .where((source) => source.key == match[1])
        .firstOrNull
        ?.threadId;
    final floor = int.tryParse(match[2]!);
    if (tid == null || floor == null) return '';
    return ref.watch(_floorExcerptProvider((tid, floor))).asData?.value ?? '';
  }

  String? get _focusedSourceKey {
    final key = widget.dockedCitation?.key;
    return key != null && key.startsWith('T') ? key.split('#').first : key;
  }

  static const List<({String label, String prompt, bool tradeOnly})>
  _allStarterPrompts = <({String label, String prompt, bool tradeOnly})>[
    (
      label: '跨帖口碑',
      prompt: '总结最近坛友对 Mac Mini M4 与静音 NAS 方案的真实口碑与避坑点',
      tradeOnly: false,
    ),
    (
      label: '个人笔记回溯',
      prompt: '回顾我近期收藏、划线批注与阅读足迹里关注最多的硬件与讨论主题',
      tradeOnly: false,
    ),
    (
      label: '版块行情',
      prompt: '梳理最近 Buy & Sell 交易区热门数码与镜头设备的真实成交价与成色参考',
      tradeOnly: true,
    ),
  ];

  @override
  void initState() {
    super.initState();
    widget.draftController.addListener(_onDraftChanged);
    widget.draftFocus.addListener(_onDraftChanged);
  }

  @override
  void didUpdateWidget(covariant AiSearchTrackView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.draftController != widget.draftController) {
      oldWidget.draftController.removeListener(_onDraftChanged);
      widget.draftController.addListener(_onDraftChanged);
    }
    if (oldWidget.draftFocus != widget.draftFocus) {
      oldWidget.draftFocus.removeListener(_onDraftChanged);
      widget.draftFocus.addListener(_onDraftChanged);
    }
  }

  @override
  void dispose() {
    widget.draftController.removeListener(_onDraftChanged);
    widget.draftFocus.removeListener(_onDraftChanged);
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onDraftChanged() {
    if (mounted) setState(() {});
  }

  LlmReasoningEffort _effectiveEffort(AppSettings settings) =>
      _effortOverride ?? settings.llmReasoningEffort;

  void _submitQuestion(String raw, {bool? overrideIncludeRemote}) {
    final q = raw.trim();
    if (q.isEmpty) return;
    final includeRemote = overrideIncludeRemote ?? widget.includeRemote;
    if (overrideIncludeRemote != null &&
        overrideIncludeRemote != widget.includeRemote) {
      widget.onToggleIncludeRemote(overrideIncludeRemote);
    }
    widget.onUpdateDockedCitation(null);
    final settings = ref.read(appSettingsProvider);
    final res = ref
        .read(aiTaskOrchestratorProvider.notifier)
        .startAiSearch(
          question: q,
          existingSession: widget.activeSession,
          includeRemoteForum: includeRemote,
          scopedBoardIds: widget.scopedBoardIds,
          effort: _effectiveEffort(settings),
          providerBuilder: widget.providerBuilder,
        );
    if (res.status == AiTaskStartStatus.concurrencyFull ||
        res.status == AiTaskStartStatus.unconfigured) {
      setState(() => _localNotice = res.message ?? '无法启动 AI 搜索任务');
    } else {
      // Leave room for the answer and evidence dock on a compact screen.
      // Rejected submissions keep their draft and focus for correction.
      if (!widget.isDialog) widget.draftFocus.unfocus();
      widget.draftController.clear();
      widget.onDismissExternalNotice?.call();
      setState(() => _localNotice = null);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollCtrl.hasClients) {
          final end = _scrollCtrl.position.maxScrollExtent;
          if (MediaQuery.disableAnimationsOf(context)) {
            _scrollCtrl.jumpTo(end);
            return;
          }
          unawaited(
            _scrollCtrl.animateTo(
              end,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
            ),
          );
        }
      });
    }
  }

  void _openThreadFloor(String tag, int floor) {
    final source = widget.activeSession?.payload.sources
        .where((src) => src.key == tag)
        .firstOrNull;
    if (source == null) {
      setState(() => _localNotice = '找不到引用来源 [$tag]。');
      return;
    }
    _openSource(source, focusFloor: floor);
  }

  void _openSource(ArtifactSourceEntry src, {int? focusFloor}) {
    if (src.origin == ArtifactSourceOrigin.web &&
        src.url != null &&
        src.url!.isNotEmpty) {
      unawaited(
        handleForumOrExternalUrl(
          context,
          ref,
          src.url!,
          mode: ForumLinkOpenMode.peek,
          onOpenThreadOverride: (sel) {
            widget.onDismissSurface();
            widget.onOpenThread(sel);
          },
          sourceLabel: 'AI 搜索来源',
        ),
      );
      return;
    }
    if (src.threadId != null && src.threadId!.isNotEmpty) {
      if (focusFloor != null) {
        unawaited(_locateFloor(src, focusFloor));
        return;
      }
      // NEVER cancel a running AI search task when jumping to a thread!
      final locator = src.postId != null && src.postId!.isNotEmpty
          ? ContainingPost(src.postId!)
          : threadTitleLocator(ref, null);
      widget.onDismissSurface();
      widget.onOpenThread(
        ThreadSelection(
          threadId: src.threadId!,
          locator: locator,
          initialTitle: src.title,
          boardId: src.boardId,
        ),
      );
    }
  }

  Future<void> _locateFloor(ArtifactSourceEntry src, int floor) async {
    final tid = src.threadId!;
    final sessionId = widget.activeSession?.id;
    String? postId;
    try {
      final posts = await ref
          .read(forumRepositoryProvider)
          .loadCachedThreadPosts(tid);
      postId = resolvePostFloors(
        posts,
      ).where((entry) => entry.floor == floor).firstOrNull?.post.id;
    } catch (_) {
      // A historical citation can outlive the local thread cache.
    }
    if (!mounted || widget.activeSession?.id != sessionId) return;
    if (postId == null) {
      // Keep the explicit floor when the original PID is no longer cached.
      await showThreadPeekSheet(
        context,
        target: ThreadLinkTarget(
          threadId: tid,
          canonicalUri: ref.read(forumAdapterProvider).threadWebUri(tid),
        ),
        targetFloor: floor,
        sourceLabel: 'AI 搜索来源 · #$floor',
        onEnterFullThread: (selection) {
          widget.onDismissSurface();
          widget.onOpenThread(selection);
        },
      );
      return;
    }
    widget.onDismissSurface();
    widget.onOpenThread(
      ThreadSelection(
        threadId: tid,
        locator: ContainingPost(postId),
        initialTitle: src.title,
        boardId: src.boardId,
        spotlightOnEnter: true,
        spotlightIsAi: true,
      ),
    );
  }

  void _openImageSource(AiCitationSource src, bool ask) {
    if (ask) {
      ref
          .read(aiStudioLaunchIntentProvider.notifier)
          .set(AiStudioLaunchIntent.forImage(imageTargetFromCitation(src)));
    }
    widget.onDismissSurface();
    widget.onOpenThread(
      ThreadSelection(
        threadId: src.threadId!,
        locator: ContainingPost(src.postId!),
        openAiOnEnter: ask,
        spotlightOnEnter: true,
        spotlightIsAi: true,
      ),
    );
  }

  EditorialCitationData _citationDataForSource(ArtifactSourceEntry src) {
    final isWeb = src.origin == ArtifactSourceOrigin.web;
    final isPost = src.key.startsWith('P');
    final forumTarget = (isWeb && src.url != null && src.url!.isNotEmpty)
        ? resolveActiveForumLink(ref, src.url!)
        : null;
    final voice = isPost
        ? EditorialCitationVoice.floor
        : (!isWeb || forumTarget != null
              ? EditorialCitationVoice.thread
              : EditorialCitationVoice.web);
    return EditorialCitationData(
      key: src.key,
      voice: voice,
      code: isPost
          ? src.key
          : (isWeb ? (forumTarget != null ? '¶' : '↗') : '¶ ${src.key}'),
      contextLabel: src.title.length > 14
          ? '${src.title.substring(0, 13)}…'
          : src.title,
      title: src.title,
      excerpt: src.excerpt,
      meta: src.meta.isNotEmpty ? src.meta : (src.url ?? ''),
      primaryActionLabel: !isWeb
          ? (isPost ? '前往原楼 →' : '前往原帖 →')
          : (forumTarget != null ? '应用内速览' : '浏览器打开 ↗'),
      onPrimaryAction: () => _openSource(src),
    );
  }

  Map<String, EditorialCitationData> _citationsMapFor(LivingArtifact? art) {
    if (art == null) return const <String, EditorialCitationData>{};
    final map = <String, EditorialCitationData>{};
    for (final src in art.payload.sources) {
      if (src.key.isEmpty) continue;
      map[src.key] = _citationDataForSource(src);
    }
    return map;
  }

  Future<void> _showHistoryMenu(BuildContext context) async {
    final profile = DejavuLayoutProfile.of(context);
    final isWide =
        profile.usesMasterDetail && !profile.prefersFullscreenCompactModals;
    final anchorRect = editorialAnchorRectFromContext(
      _historyBtnKey.currentContext,
    );

    Widget buildHistoryBody(VoidCallback close) {
      return Builder(
        builder: (ctx) {
          final tokens = DejavuThemeTokens.of(ctx);
          final type = DejavuTypography.of(ctx);
          final items = widget.history;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'AI 搜索历史 (${items.length})',
                      style: type.microCaps.copyWith(
                        fontSize: 10.5,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ),
                  if (items.isNotEmpty)
                    InkWell(
                      key: const Key('ai_search_history_clear_btn'),
                      onTap: () {
                        widget.onClearHistory();
                        close();
                      },
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rXs,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        child: Text(
                          '清空',
                          style: type.uiLabel.copyWith(
                            fontSize: 11,
                            color: tokens.semanticDanger,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              if (items.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Text(
                    '暂无历史 AI 搜索会话',
                    textAlign: TextAlign.center,
                    style: type.uiLabel.copyWith(
                      fontSize: 12,
                      color: tokens.inkMuted,
                    ),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 320),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: items.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, color: tokens.borderSubtle),
                    itemBuilder: (_, idx) {
                      final art = items[idx];
                      final selected = widget.activeSession?.id == art.id;
                      final turnCount = art.qaTurns.length;
                      final dt = DateTime.fromMillisecondsSinceEpoch(
                        art.updatedAtMs,
                        isUtc: true,
                      ).toLocal();
                      final timeStr =
                          '${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
                          '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
                      return InkWell(
                        key: Key('ai_search_history_item_${art.id}'),
                        onTap: () {
                          widget.onSelectHistorySession(art);
                          close();
                        },
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rXs,
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                          color: selected
                              ? tokens.accentAiSoft
                              : Colors.transparent,
                          child: Row(
                            children: <Widget>[
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      art.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: type.uiLabel.copyWith(
                                        fontSize: 12.5,
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: selected
                                            ? tokens.accentAi
                                            : tokens.inkPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '$turnCount 轮 · ${art.payload.sources.length} 来源 · $timeStr',
                                      style: type.metaMono.copyWith(
                                        fontSize: 10,
                                        color: tokens.inkMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              IconButton(
                                key: Key('ai_search_history_del_${art.id}'),
                                tooltip: '删除记录',
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 26,
                                  minHeight: 26,
                                ),
                                onPressed: () {
                                  widget.onDeleteHistorySession(art);
                                  close();
                                },
                                icon: Icon(
                                  FLucideIcons.trash2,
                                  size: 13.5,
                                  color: tokens.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          );
        },
      );
    }

    if (isWide) {
      await showEditorialAnchoredPopover<void>(
        context: context,
        anchorRect: anchorRect,
        width: 320,
        margin: 12,
        gap: 6,
        align: EditorialPopoverHorizontalAlign.right,
        barrierLabel: '关闭搜索历史',
        surfaceKey: const Key('ai_search_history_popover'),
        padding: const EdgeInsets.all(12),
        builder: (popCtx, close) => buildHistoryBody(close),
      );
      return;
    }

    await showEditorialAdaptiveSheet<void>(
      context: context,
      builder: (sheetCtx, _) => EditorialSheetContainer(
        title: 'AI 搜索历史',
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Material(
          type: MaterialType.transparency,
          child: buildHistoryBody(() => Navigator.of(sheetCtx).pop()),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final settings = ref.watch(appSettingsProvider);
    final orchestratorState = ref.watch(aiTaskOrchestratorProvider);
    final orchestrator = ref.read(aiTaskOrchestratorProvider.notifier);
    final aiTask = orchestratorState.taskById(AiTaskOrchestrator.globalQaKey);
    final isRunning = aiTask?.isRunning ?? false;
    final webConfig = settings.toWebSearchConfig();
    final session = widget.activeSession;
    final sources = session?.payload.sources ?? const <ArtifactSourceEntry>[];
    final citedKeys = _extractCitedKeys(session);
    final citationsMap = _citationsMapFor(session);
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final hasText = widget.draftController.text.trim().isNotEmpty;
    final showDesktopDrawer =
        widget.isDialog && widget.sourcesDrawerOpen && sources.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildSubBar(
          context,
          tokens: tokens,
          type: type,
          webEnabled: webConfig.isEnabled,
          sources: sources,
          citedKeys: citedKeys,
        ),
        Expanded(
          child: Stack(
            children: <Widget>[
              Positioned.fill(
                child: _buildBody(
                  context,
                  tokens: tokens,
                  type: type,
                  session: session,
                  aiTask: aiTask,
                  citationsMap: citationsMap,
                  orchestrator: orchestrator,
                  keyboardOpen: keyboardOpen,
                ),
              ),
              if (showDesktopDrawer) ...<Widget>[
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => widget.onToggleSourcesDrawer?.call(false),
                    child: ColoredBox(
                      color: Colors.black.withValues(
                        alpha: tokens.isDark ? 0.34 : 0.14,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 0,
                  bottom: 0,
                  right: 0,
                  width: 276,
                  child: DecoratedBox(
                    key: const Key('ai_search_sources_drawer'),
                    decoration: BoxDecoration(
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: tokens.floatingShadowColor,
                          blurRadius: 24,
                          offset: const Offset(-6, 0),
                        ),
                      ],
                    ),
                    child: IntelligenceSourcesDrawer(
                      sources: sources,
                      citedKeys: citedKeys,
                      subtitle: '点击预览摘录 · 点 ↗ 直达原帖',
                      focusedSourceKey: _focusedSourceKey,
                      onToggleFocus: (key) => _selectSourceByKey(sources, key),
                      onOpenSource: (src) {
                        widget.onToggleSourcesDrawer?.call(false);
                        _openSource(src);
                      },
                      onClose: () => widget.onToggleSourcesDrawer?.call(false),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (widget.dockedCitation != null)
          if (widget.dockedCitation!.imageKey != null)
            ImageEvidenceDock(
              widget.dockedCitation!,
              onClose: () => widget.onUpdateDockedCitation(null),
            )
          else
            DockedEvidenceBar(
              citation: widget.dockedCitation!,
              excerptOverride: _floorExcerpt(widget.dockedCitation!),
              onClose: () => widget.onUpdateDockedCitation(null),
            ),
        _buildComposerDock(
          context,
          tokens: tokens,
          type: type,
          settings: settings,
          isRunning: isRunning,
          hasText: hasText,
          onStop: () {
            if (aiTask != null) orchestrator.cancel(aiTask.id);
          },
        ),
      ],
    );
  }

  Set<String> _extractCitedKeys(LivingArtifact? art) {
    if (art == null) return const <String>{};
    final keys = <String>{};
    for (final turn in art.qaTurns) {
      for (final m in _citedKeyRegex.allMatches(turn.answerMd)) {
        keys.add(m[1] ?? m[2]!);
      }
    }
    return keys;
  }

  void _selectSourceByKey(List<ArtifactSourceEntry> sources, String key) {
    final match = sources.where((s) => s.key == key).firstOrNull;
    if (match == null) return;
    unawaited(HapticFeedback.selectionClick());
    widget.onUpdateDockedCitation(_citationDataForSource(match));
  }

  Future<void> _openSourcesPanel(
    BuildContext context, {
    required List<ArtifactSourceEntry> sources,
    required Set<String> citedKeys,
  }) async {
    unawaited(HapticFeedback.selectionClick());
    if (widget.isDialog) {
      widget.onToggleSourcesDrawer?.call(!widget.sourcesDrawerOpen);
      return;
    }
    await showEditorialAdaptiveSheet<void>(
      context: context,
      builder: (sheetCtx, _) => IntelligenceSourcesDrawer(
        sources: sources,
        citedKeys: citedKeys,
        subtitle: '点击预览摘录 · 点 ↗ 直达原帖',
        focusedSourceKey: _focusedSourceKey,
        onToggleFocus: (key) {
          _selectSourceByKey(sources, key);
          Navigator.of(sheetCtx).pop();
        },
        onOpenSource: (src) {
          Navigator.of(sheetCtx).pop();
          _openSource(src);
        },
        onClose: () => Navigator.of(sheetCtx).pop(),
        isSheet: true,
      ),
    );
  }

  Widget _buildSubBar(
    BuildContext context, {
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required bool webEnabled,
    required List<ArtifactSourceEntry> sources,
    required Set<String> citedKeys,
  }) {
    final remoteOn = widget.includeRemote;
    final hasSources = sources.isNotEmpty;
    final sourcesHighlighted =
        widget.sourcesDrawerOpen || widget.dockedCitation != null;
    return Container(
      key: const Key('ai_search_subbar'),
      constraints: const BoxConstraints(minHeight: 40),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: tokens.bgCanvas,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(12) / 12.0;
          final effectiveWidth = constraints.maxWidth / scale;
          final showStatusBadge = effectiveWidth >= (hasSources ? 540 : 470);
          final useWrappedLayout = hasSources && effectiveWidth < 340;

          final checkboxPill = Semantics(
            checked: remoteOn,
            label: '含 4D4Y 全站搜索',
            child: InkWell(
              key: const Key('ai_search_remote_checkbox'),
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
              onTap: () {
                unawaited(HapticFeedback.selectionClick());
                widget.onToggleIncludeRemote(!remoteOn);
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 4.5,
                ),
                decoration: BoxDecoration(
                  color: remoteOn ? tokens.accentAiSoft : tokens.bgSurface,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
                  border: Border.all(
                    color: remoteOn
                        ? tokens.accentAiBorder
                        : tokens.borderStrong,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: remoteOn ? tokens.accentAi : Colors.transparent,
                        borderRadius: BorderRadius.circular(3.5),
                        border: Border.all(
                          color: remoteOn
                              ? tokens.accentAi
                              : tokens.borderStrong,
                          width: 1.3,
                        ),
                      ),
                      child: remoteOn
                          ? Icon(
                              FLucideIcons.check,
                              size: 10,
                              color: tokens.inkOnAccent,
                            )
                          : null,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        '含 4D4Y 全站搜索',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.uiLabel.copyWith(
                          fontSize: 11.5,
                          fontWeight: remoteOn
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: remoteOn
                              ? tokens.accentAi
                              : tokens.inkSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );

          final sourcesBtn = InkWell(
            key: const Key('ai_search_sources_btn'),
            onTap: () => unawaited(
              _openSourcesPanel(
                context,
                sources: sources,
                citedKeys: citedKeys,
              ),
            ),
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4.5),
              decoration: BoxDecoration(
                color: sourcesHighlighted
                    ? tokens.accentAiSoft
                    : tokens.bgSurface,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                border: Border.all(
                  color: sourcesHighlighted
                      ? tokens.accentAiBorder
                      : tokens.borderSubtle,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    FLucideIcons.bookOpen,
                    size: 12.5,
                    color: sourcesHighlighted
                        ? tokens.accentAi
                        : tokens.inkSecondary,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '来源 (${sources.length})',
                    style: type.metaMono.copyWith(
                      fontSize: 11,
                      fontWeight: sourcesHighlighted
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: sourcesHighlighted
                          ? tokens.accentAi
                          : tokens.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
          );

          final historyBtn = InkWell(
            key: _historyBtnKey,
            onTap: () => unawaited(_showHistoryMenu(context)),
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            child: Container(
              key: const Key('ai_search_history_btn'),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4.5),
              decoration: BoxDecoration(
                color: tokens.bgSurface,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                border: Border.all(color: tokens.borderSubtle),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    FLucideIcons.history,
                    size: 12.5,
                    color: tokens.inkSecondary,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '历史 (${widget.history.length})',
                    style: type.metaMono.copyWith(
                      fontSize: 11,
                      color: tokens.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
          );

          final rightCluster = Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (hasSources) ...<Widget>[sourcesBtn, const SizedBox(width: 6)],
              historyBtn,
            ],
          );

          if (useWrappedLayout) {
            return Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[checkboxPill, rightCluster],
            );
          }

          return Row(
            children: <Widget>[
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Flexible(child: checkboxPill),
                      if (showStatusBadge) ...<Widget>[
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            '${remoteOn ? '本地 + 全站' : '仅本地缓存'} · ${webEnabled ? '全局联网已开' : '全局联网已关'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: type.metaMono.copyWith(
                              fontSize: 10.5,
                              color: tokens.inkMuted,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              rightCluster,
            ],
          );
        },
      ),
    );
  }

  Widget _buildBody(
    BuildContext context, {
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required LivingArtifact? session,
    required AiManagedTask? aiTask,
    required Map<String, EditorialCitationData> citationsMap,
    required AiTaskOrchestrator orchestrator,
    required bool keyboardOpen,
  }) {
    final isRunning = aiTask?.isRunning ?? false;
    final hasTurns = session != null && session.qaTurns.isNotEmpty;

    return SingleChildScrollView(
      controller: _scrollCtrl,
      key: const ValueKey<String>('ai_search_scroll_body'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: DejavuThemeTokens.maxReadingWidth,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if ((_localNotice ?? widget.externalNotice) != null) ...<Widget>[
                EditorialStatusBanner(
                  message: (_localNotice ?? widget.externalNotice)!,
                  tone: EditorialBannerTone.warn,
                  wrapActionOnNarrow: true,
                  actionLabel: '知道了',
                  onAction: () {
                    setState(() => _localNotice = null);
                    widget.onDismissExternalNotice?.call();
                  },
                ),
                const SizedBox(height: 10),
              ],
              if (aiTask != null && aiTask.isInterrupted) ...<Widget>[
                _buildInterruptedBanner(tokens, type, aiTask, orchestrator),
                const SizedBox(height: 10),
              ],
              if (aiTask != null &&
                  aiTask.isFailed &&
                  aiTask.error != null) ...<Widget>[
                _buildErrorBanner(context, aiTask.error!),
                const SizedBox(height: 10),
              ],
              if (!hasTurns && !isRunning)
                _buildEmptyState(tokens, type)
              else ...<Widget>[
                if (session != null)
                  for (var i = 0; i < session.qaTurns.length; i++)
                    _buildQaTurn(
                      tokens: tokens,
                      type: type,
                      turn: session.qaTurns[i],
                      isLastTurn: i == session.qaTurns.length - 1 && !isRunning,
                      citationsMap: citationsMap,
                    ),
                if (isRunning &&
                    aiTask != null &&
                    (session == null ||
                        aiTask.targetRoute.searchArtifactId == null ||
                        aiTask.targetRoute.searchArtifactId == session.id))
                  _buildRunningTurn(tokens, type, aiTask, orchestrator),
                if (!isRunning &&
                    !keyboardOpen &&
                    session != null &&
                    session.payload.suggestedFollowups.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  _buildFollowupList(
                    tokens,
                    type,
                    session.payload.suggestedFollowups,
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(DejavuThemeTokens tokens, DejavuTypography type) {
    final remoteOn = widget.includeRemote;
    final catalog = ref.watch(boardCatalogProvider);
    final tradeActive = ref.watch(tradeExtensionEffectiveProvider);
    final scoped = widget.scopedBoardIds;
    final tradeInScope =
        tradeActive &&
        (scoped == null ||
            scoped.isEmpty ||
            scoped.any((id) => catalog.supports(TradeExtension.id, id)));
    final starterPrompts = <({String label, String prompt, bool tradeOnly})>[
      for (final p in _allStarterPrompts)
        if (!p.tradeOnly || tradeInScope) p,
    ];
    return Column(
      key: const Key('ai_search_empty_state'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
          decoration: BoxDecoration(
            color: tokens.bgSurface,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            border: Border.all(color: tokens.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(FLucideIcons.sparkles, size: 14, color: tokens.accentAi),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      remoteOn
                          ? '本地知识库 + 4D4Y 全站 Agent 查证'
                          : '检索本地缓存与笔记，按需下载配图交给主模型查验',
                      style: type.uiLabel.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: tokens.inkPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                remoteOn
                    ? '通过本地只读 SQL、虚拟文件系统与 4D4Y 远端检索综合翻帖核验，每条结论附带可点击的 [T#]/[P#]/[W#] 原帖与外链溯源芯片。'
                    : '零网络消耗检索已缓存帖子正文、你的朱批划线/笔记/收藏/足迹与历史日报。需要查未缓存全站讨论时，勾选上方「含 4D4Y 全站搜索」。',
                style: type.quoteBody.copyWith(
                  fontSize: 12.5,
                  color: tokens.inkSecondary,
                  height: 1.55,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text(
          '示例问题 · 轻点即问',
          style: type.microCaps.copyWith(
            fontSize: 10.5,
            color: tokens.inkMuted,
          ),
        ),
        const SizedBox(height: 8),
        for (var i = 0; i < starterPrompts.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: InkWell(
              key: Key('ai_search_starter_$i'),
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              onTap: () => _submitQuestion(starterPrompts[i].prompt),
              onLongPress: () {
                widget.draftController.text = starterPrompts[i].prompt;
                widget.draftFocus.requestFocus();
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: tokens.bgSurface,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  border: Border.all(color: tokens.borderSubtle),
                ),
                child: Row(
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.accentAiSoft,
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rXs,
                        ),
                        border: Border.all(color: tokens.accentAiBorder),
                      ),
                      child: Text(
                        starterPrompts[i].label,
                        style: type.metaMono.copyWith(
                          fontSize: 10,
                          color: tokens.accentAi,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        starterPrompts[i].prompt,
                        overflow: TextOverflow.ellipsis,
                        style: type.uiLabel.copyWith(
                          fontSize: 12.5,
                          color: tokens.inkPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      FLucideIcons.arrowUpRight,
                      size: 13.5,
                      color: tokens.inkMuted,
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildQaTurn({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required ArtifactQaTurn turn,
    required bool isLastTurn,
    required Map<String, EditorialCitationData> citationsMap,
  }) {
    final expanded = _turnLedgerExpanded[turn.id] ?? false;
    final sec = (turn.elapsedMs / 1000).toStringAsFixed(1);
    return Padding(
      key: Key('ai_search_turn_${turn.id}'),
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Asymmetric user question bubble
          Align(
            alignment: Alignment.centerRight,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: tokens.bgSubtle,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  border: Border.all(color: tokens.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    Text(
                      turn.question,
                      style: type.uiLabel.copyWith(
                        fontWeight: FontWeight.w600,
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      turn.isGlobalAsk ? '范围：本地 + 4D4Y 全站' : '范围：仅本地缓存与笔记',
                      style: type.metaMono.copyWith(
                        fontSize: 10,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          // Editorial left-rule AI response block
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
                    child: InkWell(
                      key: Key('ai_search_trace_toggle_${turn.id}'),
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rPill,
                      ),
                      onTap: () => setState(
                        () => _turnLedgerExpanded[turn.id] = !expanded,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: expanded
                              ? tokens.accentAiSoft
                              : tokens.bgSubtle,
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rPill,
                          ),
                          border: Border.all(
                            color: expanded
                                ? tokens.accentAiBorder
                                : tokens.borderSubtle,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              turn.steps.isNotEmpty
                                  ? '轨迹 · ${turn.steps.length}步 · ${sec}s'
                                  : '轨迹 · ${sec}s',
                              style: type.metaMono.copyWith(
                                fontSize: 10.5,
                                color: expanded
                                    ? tokens.accentAi
                                    : tokens.inkMuted,
                                fontWeight: expanded
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                              ),
                            ),
                            const SizedBox(width: 3),
                            Icon(
                              expanded
                                  ? FLucideIcons.chevronUp
                                  : FLucideIcons.chevronDown,
                              size: 12,
                              color: expanded
                                  ? tokens.accentAi
                                  : tokens.inkMuted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (expanded && turn.steps.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 6),
                    EditorialLiveStepLedger(
                      thumbnailBuilder: ReadingThumbnail.new,
                      phase: EditorialAiProgressPhase.completed,
                      headline: turn.auditSummary,
                      receiptSummary: turn.auditSummary,
                      steps: mapAiStepEntries(turn.steps),
                      elapsedMs: turn.elapsedMs,
                      initiallyExpanded: true,
                    ),
                  ],
                  const SizedBox(height: 8),
                ],
                AiEditorialMarkdownView(
                  markdown: turn.answerMd,
                  citationsByKey: {
                    ...citationsMap,
                    for (final src in turn.citations.where(
                      (c) => c.imageKey != null,
                    ))
                      for (final key in [src.key, src.label])
                        key: imageEvidenceData(
                          src,
                          locate: () => _openImageSource(src, false),
                          ask: () => _openImageSource(src, true),
                        ),
                  },
                  enableHoverPopover: false,
                  onTapThreadFloorTag: _openThreadFloor,
                  onSelectCitation: widget.onUpdateDockedCitation,
                ),
                if (isLastTurn && !turn.isGlobalAsk) ...<Widget>[
                  const SizedBox(height: 10),
                  Container(
                    key: const Key('ai_search_local_upgrade_banner'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.bgSubtle,
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rSm,
                      ),
                      border: Border.all(color: tokens.borderSubtle),
                    ),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          '本次仅查本地缓存与笔记',
                          style: type.metaMono.copyWith(
                            fontSize: 11,
                            color: tokens.inkMuted,
                          ),
                        ),
                        InkWell(
                          key: const Key('ai_search_upgrade_remote_btn'),
                          onTap: () => _submitQuestion(
                            turn.question,
                            overrideIncludeRemote: true,
                          ),
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rXs,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 2,
                            ),
                            child: Text(
                              '勾选全站补充查证 →',
                              style: type.metaMono.copyWith(
                                fontSize: 11,
                                color: tokens.accentAi,
                                fontWeight: FontWeight.w700,
                              ),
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
        ],
      ),
    );
  }

  Widget _buildRunningTurn(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    AiManagedTask aiTask,
    AiTaskOrchestrator orchestrator,
  ) {
    final snap = aiTask.ledger;
    final buffer = orchestrator.streamBufferFor(aiTask.id);
    return Column(
      key: const Key('ai_search_running_turn'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (aiTask.activeQuestion.isNotEmpty) ...<Widget>[
          Align(
            alignment: Alignment.centerRight,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: tokens.bgSubtle,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  border: Border.all(color: tokens.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    Text(
                      aiTask.activeQuestion,
                      style: type.uiLabel.copyWith(
                        fontWeight: FontWeight.w600,
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      (aiTask.replayPayload?.includeRemoteForum ??
                              widget.includeRemote)
                          ? '范围：本地 + 4D4Y 全站'
                          : '范围：仅本地缓存与笔记',
                      style: type.metaMono.copyWith(
                        fontSize: 10,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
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
              if (snap != null)
                EditorialLiveStepLedger(
                  thumbnailBuilder: ReadingThumbnail.new,
                  phase: mapAiRunPhase(snap.phase),
                  headline: snap.headline ?? '正在检索与核验…',
                  steps: mapAiStepEntries(snap.steps),
                  elapsedMs: aiTask.liveElapsedMs(
                    DateTime.now().toUtc().millisecondsSinceEpoch,
                  ),
                  effortLabel: snap.effortLabel,
                  onStop: () => orchestrator.cancel(aiTask.id),
                  onSkipTool: (tool) =>
                      orchestrator.requestSkipTool(aiTask.id, tool),
                ),
              if (buffer != null)
                StreamingAiMarkdown(
                  buffer: buffer,
                  placeholder: const SizedBox.shrink(),
                )
              else if (aiTask.streamedText.isNotEmpty)
                AiEditorialMarkdownView(
                  markdown: aiTask.streamedText,
                  isStreaming: true,
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildFollowupList(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    List<String> followups,
  ) {
    return Column(
      key: const Key('ai_search_followups'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          '继续追问（点击直发 · 长按微调）',
          style: type.microCaps.copyWith(fontSize: 10, color: tokens.inkMuted),
        ),
        const SizedBox(height: 6),
        for (var i = 0; i < followups.take(3).length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: InkWell(
              key: Key('ai_search_followup_$i'),
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              onTap: () => _submitQuestion(followups[i]),
              onLongPress: () {
                widget.draftController.text = followups[i];
                widget.draftFocus.requestFocus();
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: tokens.bgSurface,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  border: Border.all(color: tokens.borderSubtle),
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        followups[i],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.uiLabel.copyWith(
                          fontSize: 12.5,
                          color: tokens.inkSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      FLucideIcons.cornerDownLeft,
                      size: 12,
                      color: tokens.inkMuted,
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildInterruptedBanner(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    AiManagedTask task,
    AiTaskOrchestrator orchestrator,
  ) {
    return DejavuSurface(
      color: tokens.semanticDangerSoft,
      borderColor: tokens.semanticDangerBorder,
      padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          Text(
            '${task.title} · ${task.currentStepHeadline}',
            style: type.uiLabel.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: tokens.inkPrimary,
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
                onPressed: () => unawaited(
                  orchestrator.replayInterruptedTask(
                    task.id,
                    providerBuilder: widget.providerBuilder,
                  ),
                ),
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

  Widget _buildErrorBanner(BuildContext context, Object err) {
    if (err is LlmOutputLimitException) {
      return EditorialStatusBanner(
        message: '回答触发单次输出上限（${err.limit} Token）。',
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
    );
  }

  Widget _buildComposerDock(
    BuildContext context, {
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required AppSettings settings,
    required bool isRunning,
    required bool hasText,
    required VoidCallback onStop,
  }) {
    final remoteOn = widget.includeRemote;
    return Container(
      key: const Key('ai_search_composer_dock'),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(top: BorderSide(color: tokens.borderSubtle)),
      ),
      padding: EdgeInsets.fromLTRB(
        12,
        8,
        12,
        8 + (widget.isDialog ? 0 : MediaQuery.paddingOf(context).bottom),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: DejavuThemeTokens.maxReadingWidth,
          ),
          child: Container(
            decoration: BoxDecoration(
              color: tokens.bgSubtle,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
              border: Border.all(
                color: widget.draftFocus.hasFocus
                    ? tokens.accentAi
                    : tokens.borderStrong,
              ),
            ),
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Focus(
                  onKeyEvent: (node, event) {
                    if (event is KeyDownEvent &&
                        event.logicalKey == LogicalKeyboardKey.enter &&
                        !HardwareKeyboard.instance.isShiftPressed &&
                        !HardwareKeyboard.instance.isControlPressed &&
                        !HardwareKeyboard.instance.isMetaPressed) {
                      if (!isRunning && hasText) {
                        _submitQuestion(widget.draftController.text);
                        return KeyEventResult.handled;
                      }
                    }
                    return KeyEventResult.ignored;
                  },
                  child: TextField(
                    key: const Key('ai_search_composer_input'),
                    controller: widget.draftController,
                    focusNode: widget.draftFocus,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.newline,
                    style: type.uiLabel.copyWith(fontSize: 13.5, height: 1.45),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 2),
                      hintText: widget.activeSession != null
                          ? '继续追问细节、反方观点或补充查证…'
                          : (remoteOn
                                ? '提问：AI 将查本地知识库并联网检索 4D4Y 原帖…'
                                : '提问：AI 将检索本地缓存、划线笔记、收藏与日报…'),
                      hintStyle: type.uiLabel.copyWith(
                        fontSize: 13,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        remoteOn ? '✦ 本地知识库 + 4D4Y 全站' : '✦ 本地缓存与笔记 · 按需取图',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.metaMono.copyWith(
                          fontSize: 10.5,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    AiEffortSplitSendButton(
                      selected: _effectiveEffort(settings),
                      isLocalOverride: _effortOverride != null,
                      onEffortChanged: (effort) => setState(
                        () => _effortOverride =
                            effort == settings.llmReasoningEffort
                            ? null
                            : effort,
                      ),
                      canSend: hasText,
                      generating: isRunning,
                      effortKey: const Key('ai_search_effort_selector'),
                      sendKey: const Key('ai_search_send_btn'),
                      stopKey: const Key('ai_search_stop_btn'),
                      onSend: () =>
                          _submitQuestion(widget.draftController.text),
                      onStop: onStop,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
