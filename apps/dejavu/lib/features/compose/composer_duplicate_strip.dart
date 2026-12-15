import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../ai_studio/ai_studio_ui_bridge.dart';
import '../ai_studio/forum_agent_context.dart';
import '../ai_studio/forum_intelligence_source.dart';
import '../reader/thread_peek_sheet.dart';
import 'composer_ai_controls.dart';

final composerDuplicateAgentProvider = Provider<ForumResearchAgent?>((ref) {
  final request = ref.watch(
    quickEditorialRequestProvider(AiFeature.prePostDuplicateCheck),
  );
  if (request == null) return null;
  final repo = ref.watch(forumRepositoryProvider);
  final intelligence = ref.watch(boardIntelligenceProvider);
  return ForumResearchAgent(
    request: request,
    store: ref.watch(livingArtifactStoreProvider),
    prompts: request.prompts,
    forum: ForumAgentContext(
      repository: repo,
      prePostCheck: true,
      visibleBoardIds: ref.watch(visibleRootBoardIdsProvider),
      profileStatsStore: ref.watch(profileStatsStoreProvider),
      intelligenceSource: ForumIntelligenceSource(
        repo,
        ref.watch(summaryStoreProvider),
        ref.watch(hotRadarStoreProvider),
        () => intelligence,
      ),
    ),
  );
});

// Keep dismissals in this app session only, scoped to one draft.
final _ignoredDrafts = Provider((ref) => <String>{});

class ComposerDuplicateStrip extends ConsumerStatefulWidget {
  const ComposerDuplicateStrip({
    required this.draftId,
    required this.createdAt,
    required this.boardId,
    required this.subject,
    required this.body,
    required this.typeName,
    required this.offline,
    required this.onSave,
    required this.closeSavedDraft,
    required this.onRunning,
    super.key,
  });
  final String draftId, boardId, subject, body;
  final DateTime createdAt;
  final String? typeName;
  final bool offline;
  final Future<bool> Function() onSave;
  final bool Function() closeSavedDraft;
  final ValueChanged<bool> onRunning;
  @override
  ConsumerState<ComposerDuplicateStrip> createState() =>
      ComposerDuplicateStripState();
}

class ComposerDuplicateStripState
    extends ConsumerState<ComposerDuplicateStrip> {
  LlmCancelToken? _token;
  AiStepLedgerSnapshot _ledger = AiStepLedgerSnapshot.empty;
  AiStageProgress? _stage;
  PrePostDuplicateCheckResult? _result;
  bool _expanded = false, _leaving = false;
  String? _error;
  (String, String, String?)? _checked;
  (String, String, String?) get _draft =>
      (widget.subject.trim(), widget.body, widget.typeName);

  void cancel() {
    _token?.cancel();
    _token = null;
  }

  void stop() {
    cancel();
    setState(() {
      _stage = null;
    });
    widget.onRunning(false);
  }

  @override
  void dispose() {
    cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(ComposerDuplicateStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.draftId != widget.draftId ||
        oldWidget.createdAt != widget.createdAt) {
      cancel();
      _result = null;
      _checked = null;
      _error = null;
      _expanded = false;
    }
  }

  Future<void> _check() async {
    if (_token != null || _leaving) return;
    if (widget.subject.trim().runes.length < 4) {
      setState(() => _error = '请先输入至少四个字的标题');
      return;
    }
    final token = LlmCancelToken();
    final draft = _draft;
    setState(() {
      _token = token;
      _ledger = AiStepLedgerSnapshot.empty;
      _error = null;
      _stage = null;
    });
    widget.onRunning(true);
    try {
      if (widget.offline) throw const LlmNetworkException('当前离线，联网后可搜论坛判重');
      final agent = ref.read(composerDuplicateAgentProvider);
      if (agent == null) throw const LlmAuthException(composerAiNotConfigured);
      final result = await agent.checkDuplicateBeforePost(
        boardId: widget.boardId,
        subject: draft.$1,
        body: draft.$2,
        typeName: draft.$3,
        cancelToken: token,
        onLedger: (ledger) {
          if (mounted && !token.isCancelled) setState(() => _ledger = ledger);
        },
        onProgress: (stage) {
          if (mounted && !token.isCancelled) setState(() => _stage = stage);
        },
      );
      token.check();
      _checked = draft;
      _result = result;
      _expanded = true;
    } catch (e) {
      if (!token.isCancelled) _error = composerAiError(e);
    } finally {
      if (mounted && _token == token) {
        setState(() => _token = null);
        widget.onRunning(false);
      }
    }
  }

  void _dismiss() {
    ref.read(_ignoredDrafts).add(widget.draftId);
    setState(() {
      _result = null;
      _error = null;
    });
  }

  Future<void> _handoff({ThreadSelection? selection}) async {
    if (_leaving || _result == null) return;
    final result = _result!;
    void close() {
      if (result != _result || !widget.closeSavedDraft()) {
        throw const LlmOtherException('草稿或页面已变化，已取消跳转');
      }
    }

    final search = ref.read(globalSearchLauncherProvider).openSearch;
    final openThread = ref.read(forumLinkNavigationHandleProvider).openThread;
    final store = ref.read(livingArtifactStoreProvider);
    setState(() => _leaving = true);
    try {
      if (!await widget.onSave()) {
        throw const LlmOtherException('草稿未能保存，已留在书写坞');
      }
      if (!mounted) return;
      if (selection != null) {
        if (openThread == null) throw const LlmOtherException('暂时无法打开原帖');
        close();
        openThread(selection);
      } else {
        if (search == null) throw const LlmOtherException('暂时无法打开 AI 搜索');
        await store.save(result.artifact);
        if (!mounted) return;
        close();
        search(
          startInAi: true,
          initialAiArtifactId: result.artifact.id,
          initialIncludeRemote: true,
        );
      }
    } catch (e) {
      if (mounted) {
        _error = e is LlmException ? composerAiError(e) : '交接失败，已保留草稿与判重结果';
      }
    } finally {
      if (mounted) setState(() => _leaving = false);
    }
  }

  Future<void> _peek(PrePostDuplicateMatch match) {
    final tid = match.threadId;
    return showThreadPeekSheet(
      context,
      target: ThreadLinkTarget(
        threadId: tid,
        canonicalUri: ref.read(forumAdapterProvider).threadWebUri(tid),
      ),
      targetFloor: match.jumpFloor,
      sourceLabel: '发帖前判重 · #${match.jumpFloor}',
      enterLabel: '保存草稿并跳转原帖',
      onEnterFullThread: (selection) => _handoff(selection: selection),
    );
  }

  Widget _running() {
    final ledger = _ledger;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: SingleChildScrollView(
            primary: false,
            child:
                (ledger.steps.isEmpty || _stage?.stepIndex == 3) &&
                    _stage != null
                ? Row(
                    children: [
                      Expanded(child: ComposerAiStage(_stage!)),
                      ComposerAiAction('停止', stop, icon: FLucideIcons.square),
                    ],
                  )
                : EditorialLiveStepLedger(
                    phase: EditorialAiProgressPhase.tooling,
                    headline: ledger.headline ?? _stage?.title ?? '搜论坛判重',
                    steps: mapAiStepEntries(ledger.steps),
                    elapsedMs: ledger.elapsedMs,
                    maxTimelineHeight: 82,
                    onStop: stop,
                    onSkipTool: (tool) {
                      if (tool == 'forum_sync') _token?.skipForumSync();
                    },
                  ),
          ),
        ),
        const SizedBox(
          height: 2,
          child: EditorialAiHairline(phase: EditorialAiProgressPhase.tooling),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (ref.read(_ignoredDrafts).contains(widget.draftId) ||
        (_token == null &&
            _result == null &&
            widget.subject.trim().runes.length < 4)) {
      return const SizedBox.shrink();
    }
    if (_token != null) return _running();
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final trade = ref.watch(tradeExtensionProvider);
    final result = _result;
    final stale = result != null && _checked != _draft;
    final countText = PrePostDuplicateCheckResult.matchCountText(
      result?.matches.length ?? 0,
    );
    final label = result == null
        ? trade.applies(widget.boardId)
              ? '发帖前可检索同款近期行情与历史挂盘'
              : '发帖前可调用 AI 搜索检索 4D4Y 是否已有同类讨论或解法'
        : stale
        ? '草稿已更新 · 上次判重结果'
        : !result.searchedRemote
        ? result.verdict
        : result.hasDuplicates
        ? 'AI 判重结论：$countText'
        : '未发现明显重复讨论，放心发帖 ✓';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 28,
          key: const Key('composer_duplicate_strip'),
          child: LayoutBuilder(
            builder: (context, box) {
              final narrow = box.maxWidth < 410;
              return Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: t.accentAi,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Tooltip(
                      message: label,
                      child: Text(
                        narrow &&
                                !stale &&
                                result != null &&
                                result.searchedRemote
                            ? result.hasDuplicates
                                  ? countText
                                  : '未发现明显重复 ✓'
                            : label,
                        style: type.uiLabel.copyWith(
                          fontSize: 11.5,
                          height: 1.2,
                          color: result == null ? t.inkMuted : t.inkSecondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  if (result == null)
                    ComposerAiAction(
                      '搜论坛判重',
                      _check,
                      icon: FLucideIcons.sparkles,
                    )
                  else ...[
                    ComposerAiAction(
                      _expanded ? '收起' : '展开',
                      () => setState(() => _expanded = !_expanded),
                      icon: _expanded
                          ? FLucideIcons.chevronUp
                          : FLucideIcons.chevronDown,
                      iconOnly: narrow,
                    ),
                    ComposerAiAction(
                      '重查',
                      _check,
                      icon: FLucideIcons.rotateCcw,
                      iconOnly: narrow,
                    ),
                  ],
                  ComposerAiAction(
                    '本次草稿忽略判重',
                    _dismiss,
                    icon: FLucideIcons.x,
                    iconOnly: true,
                  ),
                ],
              );
            },
          ),
        ),
        if (_error != null || (result != null && _expanded))
          Flexible(
            child: SingleChildScrollView(
              primary: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_error case final error?)
                    EditorialStatusBanner(
                      message: error,
                      tone: EditorialBannerTone.warn,
                      actionLabel: '关闭',
                      onAction: () => setState(() => _error = null),
                      wrapActionOnNarrow: true,
                    ),
                  if (result != null && _expanded) ...[
                    if (result.verdict != countText || stale)
                      Text(
                        result.verdict,
                        style: type.uiLabel.copyWith(color: t.accentAi),
                      ),
                    for (final match in result.matches) _match(match, trade),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: ComposerAiAction(
                        '在 AI 搜索中继续追问 →',
                        _leaving ? null : _handoff,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _match(PrePostDuplicateMatch match, TradeExtension trade) {
    final thread = match.thread;
    final price = trade
        .signal(thread.boardId, thread.title, parsed: thread.tradeSignal)
        ?.priceText;
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    void peek() => _peek(match);
    return InkWell(
      onTap: peek,
      key: Key('composer_match_${thread.id}'),
      child: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: t.borderSubtle)),
        ),
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              thread.title,
              style: type.uiLabel.copyWith(
                color: t.inkPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${thread.replyCount} 回 · ${thread.createdDate.toIso8601String().substring(0, 10)}',
                  style: type.metaMono.copyWith(
                    fontSize: 11,
                    color: t.inkMuted,
                  ),
                ),
                if (price != null && price.isNotEmpty)
                  Text(
                    price,
                    style: type.metaMono.copyWith(color: t.semanticPositive),
                  ),
                AiCitationChip(label: '#${match.jumpFloor}', onTap: peek),
              ],
            ),
            Text(
              match.reason,
              style: type.uiLabel.copyWith(color: t.inkSecondary, height: 1.5),
            ),
          ],
        ),
      ),
    );
  }
}
