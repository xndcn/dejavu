import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../reader/image_reading_widgets.dart';
import 'ai_studio_ui_bridge.dart';
import 'daily_brief_view.dart';
import 'daily_streaming.dart';
import 'daily_window_catalog.dart';
import 'daily_catchup_card.dart';
import 'daily_topic_group.dart';
import 'daily_reading.dart';
import 'markdown_editorial_view.dart';

/// Renders Today's Catchup view (and read-only editions list for past days' "当天追平" tab, §8.1).
class DailyTodayView extends StatefulWidget {
  const DailyTodayView({
    required this.editions,
    required this.dismissedCardIds,
    required this.preOpenSeenUpToMs,
    required this.localActiveCount,
    this.localNewCount = 0,
    this.showFreshRequest = 0,
    this.nowMs,
    required this.lastEditionToMs,
    required this.showCatchupBar,
    required this.running,
    required this.stageProgress,
    this.stepLedger,
    this.elapsedMs = 0,
    required this.streamingEdition,
    required this.legacyEntries,
    required this.focusedCardId,
    required this.developerMode,
    required this.currentMaxFloorByTid,
    required this.invalidatedCardIds,
    required this.regeneratingCardIds,
    required this.boardLabel,
    required this.onTriggerCatchup,
    required this.onStopCatchup,
    this.onSkipTool,
    required this.onDiscardPartialEdition,
    required this.onJumpFloor,
    required this.onOpenThread,
    required this.onToggleDismiss,
    this.onRegenerateCard,
    this.onPreviewFloor,
    this.onInspectRunId,
    this.stickyCatchupBarExternallyRendered = false,
    this.topInsertBanner,
    this.onOpenThreadFloor,
    super.key,
  });

  /// Editions sorted ascending by `toMs` (this view renders newest first).
  final List<CatchupEdition> editions;
  final Set<String> dismissedCardIds;

  /// Snapshot of `seenUpToMs` captured BEFORE opening the page (for the "上次来访 HH:MM" divider).
  final int preOpenSeenUpToMs;
  final int localActiveCount;
  final int localNewCount;
  final int showFreshRequest;
  final int? nowMs;
  final int? lastEditionToMs;
  final bool showCatchupBar;
  final bool running;
  final AiStageProgress? stageProgress;
  final AiStepLedgerSnapshot? stepLedger;
  final int elapsedMs;
  final CatchupEdition? streamingEdition;
  final List<TimelineDeltaEntry> legacyEntries;
  final String? focusedCardId;
  final bool developerMode;
  final Map<String, int> currentMaxFloorByTid;
  final Set<String> invalidatedCardIds;
  final Set<String> regeneratingCardIds;
  final String Function(String boardId) boardLabel;
  final VoidCallback onTriggerCatchup;
  final VoidCallback onStopCatchup;
  final void Function(String toolName)? onSkipTool;
  final ValueChanged<String> onDiscardPartialEdition;
  final void Function(CatchupCard card, int floor, String? postId) onJumpFloor;
  final void Function(String threadId, String title, String boardId)
  onOpenThread;
  final ValueChanged<CatchupCard> onToggleDismiss;
  final ValueChanged<CatchupCard>? onRegenerateCard;
  final Future<String?> Function(String threadId, int floor, String? postId)?
  onPreviewFloor;
  final ValueChanged<String>? onInspectRunId;
  final void Function(
    String threadId,
    String title,
    String boardId,
    int? floor,
    String? postId,
  )?
  onOpenThreadFloor;
  final bool stickyCatchupBarExternallyRendered;

  /// Optional contextual editorial slip rendered directly beneath the catchup
  /// bar (e.g., yesterday's unsealed journal slip in Plan A).
  final Widget? topInsertBanner;

  @override
  State<DailyTodayView> createState() => _DailyTodayViewState();
}

class _DailyTodayViewState extends State<DailyTodayView> {
  final Set<String> _expandedRestEditions = <String>{};
  final Set<String> _expandedOlderEditions = <String>{};
  bool _legacyExpanded = false;
  final _openCatalogs = <String>{};
  final _savedFilters = <String, ({DailyWindowFilter filter, bool hide})>{};
  final _anchors = <String, GlobalKey>{};

  DailyWindowFilter? _activeFilter(String id) => _openCatalogs.contains(id)
      ? _savedFilters[id]?.filter ?? DailyWindowFilter.all
      : null;

  Widget _catalog(
    CatchupEdition edition,
    DailyWindowCatalog catalog,
    DailyWindowFilter initial,
  ) => DailyWindowCatalogView(
    key: ValueKey((edition.id, initial, widget.showFreshRequest)),
    catalog: catalog,
    initialFilter: initial,
    initialHide: _savedFilters[edition.id]?.hide ?? false,
    onChanged: (filter, hide) =>
        _savedFilters[edition.id] = (filter: filter, hide: hide),
    onOpen: (r) => _peekRow(edition, r),
  );

  @override
  void didUpdateWidget(DailyTodayView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.showFreshRequest != widget.showFreshRequest) {
      final edition = widget.editions.lastOrNull;
      if (edition != null) _showFresh(edition);
    }
  }

  void _showFresh(CatchupEdition edition) {
    setState(() {
      _expandedOlderEditions.add(edition.id);
      _openCatalogs.add(edition.id);
      _savedFilters[edition.id] = (
        filter: DailyWindowFilter.fresh,
        hide: _savedFilters[edition.id]?.hide ?? false,
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _anchors[edition.id]?.currentContext;
      if (!mounted || target == null) return;
      Scrollable.ensureVisible(
        target,
        alignment: 0.08,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : DejavuMotion.standard(context),
        curve: DejavuMotion.standardCurve,
      );
    });
  }

  void _peekRow(CatchupEdition edition, CatchupRestRow r) {
    final reads = DailyReads.of(context);
    if (reads != null) {
      reads.open(
        DailyPeekContext.issue(
          edition,
          r.threadId,
          r.title,
          r.boardId,
          catalog: true,
        ),
        r.isNewInWindow ? 1 : null,
        null,
      );
      return;
    }
    if (widget.onOpenThreadFloor != null) {
      widget.onOpenThreadFloor!(
        r.threadId,
        r.title,
        r.boardId,
        r.isNewInWindow ? 1 : null,
        null,
      );
    } else {
      widget.onOpenThread(r.threadId, r.title, r.boardId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    // Only saved editions participate in folding and the last-visit divider.
    final descending = widget.editions.reversed.toList();
    final hasUnseen =
        widget.preOpenSeenUpToMs > 0 &&
        descending.any((e) => e.toMs > widget.preOpenSeenUpToMs);
    final hasOlder =
        widget.preOpenSeenUpToMs > 0 &&
        descending.any((e) => e.toMs <= widget.preOpenSeenUpToMs);
    final showLastVisitDivider = hasUnseen && hasOlder;
    final firstNonQuietIndex = descending.indexWhere((e) => !e.isQuiet);
    final primaryExpandedIndex = firstNonQuietIndex >= 0
        ? firstNonQuietIndex
        : 0;
    var dividerInserted = false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _CatchupHeader(
          position:
              widget.running &&
                  (descending.isNotEmpty || widget.legacyEntries.isNotEmpty)
              ? Scrollable.maybeOf(context, axis: Axis.vertical)?.position
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.showCatchupBar &&
                  !widget.stickyCatchupBarExternallyRendered) ...<Widget>[
                _buildCatchupBarOrProgress(tokens, type),
                const SizedBox(height: 16),
              ],
              if (!widget.running &&
                  widget.topInsertBanner != null) ...<Widget>[
                widget.topInsertBanner!,
                const SizedBox(height: 14),
              ],
              if (widget.running &&
                  widget.streamingEdition != null) ...<Widget>[
                DailyLiveCanvas(
                  child: _buildEditionBlock(
                    context,
                    tokens,
                    type,
                    widget.streamingEdition!,
                    isLiveStreaming: true,
                  ),
                ),
                const SizedBox(height: 18),
              ],
            ],
          ),
        ),
        if (descending.isEmpty &&
            !widget.running &&
            widget.legacyEntries.isEmpty) ...<Widget>[
          EditorialEmptyState(
            icon: FLucideIcons.sparkles,
            title: widget.showCatchupBar ? '今天还没有追平记录' : '当天没有追平记录',
            subtitle: widget.showCatchupBar
                ? '点击上方「追平」，查看自今天 00:00 以来的新发表与新回复。'
                : '该日期没有保存追平卡片。',
          ),
        ] else ...<Widget>[
          for (var i = 0; i < descending.length; i++) ...<Widget>[
            if (showLastVisitDivider &&
                !dividerInserted &&
                descending[i].toMs <= widget.preOpenSeenUpToMs) ...<Widget>[
              () {
                dividerInserted = true;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: _buildLastVisitDivider(tokens, type),
                );
              }(),
            ],
            if (i > primaryExpandedIndex &&
                !descending[i].isQuiet &&
                !descending[i].partial &&
                !_expandedOlderEditions.contains(descending[i].id))
              _buildCollapsedEditionRow(
                tokens,
                type,
                descending[i],
                isUnseen:
                    widget.preOpenSeenUpToMs > 0 &&
                    descending[i].toMs > widget.preOpenSeenUpToMs,
              )
            else
              _buildEditionBlock(
                context,
                tokens,
                type,
                descending[i],
                isLiveStreaming: false,
                canCollapse:
                    i > primaryExpandedIndex &&
                    !descending[i].isQuiet &&
                    !descending[i].partial,
              ),
            if (i < descending.length - 1) const SizedBox(height: 14),
          ],
        ],
        if (widget.legacyEntries.isNotEmpty) ...<Widget>[
          const SizedBox(height: 22),
          _buildLegacySection(tokens, type),
        ],
      ],
    );
  }

  Widget _buildCatchupBarOrProgress(
    DejavuThemeTokens tokens,
    DejavuTypography type,
  ) {
    if (widget.running) {
      final p = widget.stageProgress;
      final snap = widget.stepLedger;
      final steps = snap != null && snap.steps.isNotEmpty
          ? mapAiStepEntries(snap.steps)
          : <EditorialLiveStep>[
              EditorialLiveStep(
                id: 'stage_${p?.stepIndex ?? 1}',
                title: p?.title ?? '正在同步版块',
                detail: p?.detail ?? '准备追平窗口…',
                status: EditorialStepStatus.running,
              ),
            ];
      final headline = snap?.headline?.trim().isNotEmpty == true
          ? snap!.headline!
          : (p?.title ?? '正在同步版块');
      return EditorialLiveStepLedger(
        thumbnailBuilder: ReadingThumbnail.new,
        key: const Key('daily_catchup_progress_card'),
        phase: snap != null
            ? mapAiRunPhase(snap.phase)
            : EditorialAiProgressPhase.tooling,
        headline: headline,
        steps: steps,
        elapsedMs: widget.elapsedMs > 0
            ? widget.elapsedMs
            : (snap?.elapsedMs ?? 0),
        effortLabel: snap?.effortLabel,
        maxTimelineHeight: 280,
        onSkipTool: widget.onSkipTool,
        onStop: widget.onStopCatchup,
      );
    }
    return Container(
      key: const Key('daily_catchup_bar'),
      padding: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          DailyActivityText(
            lastEditionToMs: widget.lastEditionToMs,
            nowMs: widget.nowMs ?? DateTime.now().millisecondsSinceEpoch,
            newCount: widget.localNewCount,
            repliedCount: widget.localActiveCount - widget.localNewCount,
          ),
          EditorialButton(
            key: const Key('daily_catchup_trigger_btn'),
            label: '追平',
            icon: FLucideIcons.sparkles,
            variant: EditorialButtonVariant.ai,
            compact: true,
            onPressed: widget.onTriggerCatchup,
          ),
        ],
      ),
    );
  }

  Widget _buildLastVisitDivider(
    DejavuThemeTokens tokens,
    DejavuTypography type,
  ) {
    return Row(
      key: const Key('daily_last_visit_divider'),
      children: <Widget>[
        Expanded(child: Divider(height: 1, color: tokens.accentPrimary)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Text(
            '上次来访 ${dailyHourMinute(widget.preOpenSeenUpToMs)}',
            style: type.metaMono.copyWith(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: tokens.accentPrimary,
            ),
          ),
        ),
        Expanded(child: Divider(height: 1, color: tokens.accentPrimary)),
      ],
    );
  }

  static final RegExp _stripBriefTagRegex = RegExp(r'\[T\d+(?:#\d+楼?)?\]');

  Widget _buildCollapsedEditionRow(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    CatchupEdition edition, {
    required bool isUnseen,
  }) {
    final rawPulse = edition.brief != null
        ? edition.brief!.pulse
              .replaceAll(_stripBriefTagRegex, '')
              .replaceAll(RegExp(r'\s{2,}'), ' ')
              .trim()
        : '';
    final summary = edition.brief != null
        ? (rawPulse.isNotEmpty
              ? rawPulse
              : (edition.brief!.isDelta &&
                        edition.brief!.leadStories.isEmpty &&
                        edition.brief!.scanCount == 0
                    ? '增量续刊 · 本时段无新增实质反转'
                    : '${edition.brief!.leadStories.length} 条头条 · ${edition.brief!.scanCount} 条速览'))
        : 'AI 精读 ${edition.cards.length} 帖${edition.partial ? ' · 部分完成' : ''}';
    return Material(
      key: Key('catchup_edition_collapsed_${edition.id}'),
      color: tokens.bgSurface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
        side: BorderSide(color: tokens.borderSubtle),
      ),
      child: InkWell(
        key: Key('catchup_edition_expand_${edition.id}'),
        onTap: () => setState(() => _expandedOlderEditions.add(edition.id)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
          child: Row(
            children: <Widget>[
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${dailyHourMinute(edition.toMs)} 期',
                    style: type.metaMono.copyWith(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: tokens.inkSecondary,
                    ),
                  ),
                  if (edition.hasActivityBreakdown)
                    Text(
                      '${edition.newThreadCount}新 · ${edition.repliedThreadCount}回',
                      style: type.metaMono.copyWith(
                        fontSize: 10,
                        color: tokens.inkMuted,
                      ),
                    ),
                ],
              ),
              if (edition.brief?.isDelta == true) ...<Widget>[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.bgSubtle,
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                    border: Border.all(color: tokens.borderSubtle),
                  ),
                  child: Text(
                    '续刊',
                    style: type.metaMono.copyWith(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.inkMuted,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  summary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.uiLabel.copyWith(
                    fontSize: 12.8,
                    color: tokens.inkSecondary,
                  ),
                ),
              ),
              if (isUnseen) ...<Widget>[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5.5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.accentAiSoft,
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                  ),
                  child: Text(
                    '未看',
                    style: type.metaMono.copyWith(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: tokens.accentAi,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 6),
              Icon(FLucideIcons.chevronDown, size: 14, color: tokens.inkMuted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEditionBlock(
    BuildContext context,
    DejavuThemeTokens tokens,
    DejavuTypography type,
    CatchupEdition edition, {
    required bool isLiveStreaming,
    bool canCollapse = false,
  }) {
    if (edition.isQuiet) {
      final filter = _activeFilter(edition.id);
      return Container(
        key: Key('catchup_edition_quiet_${edition.id}'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: tokens.bgSubtle,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
          border: Border.all(color: tokens.borderSubtle),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              edition.statusLine ??
                  '${dailyHourMinute(edition.fromMs)}–${dailyHourMinute(edition.toMs)} · 情报版块无新动态',
              style: type.metaMono.copyWith(
                fontSize: 12,
                color: tokens.inkMuted,
              ),
            ),
            if (edition.rest.isNotEmpty) ...[
              Align(
                key: _anchors.putIfAbsent(edition.id, GlobalKey.new),
                alignment: Alignment.centerLeft,
                child: InkWell(
                  key: Key('catchup_rest_toggle_${edition.id}'),
                  onTap: () => setState(() {
                    if (filter == null) {
                      _openCatalogs.add(edition.id);
                    } else {
                      _openCatalogs.remove(edition.id);
                    }
                  }),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Text(
                      filter == null
                          ? '查看窗内 ${edition.rest.length} 帖 ▾'
                          : '收起 ▴',
                      style: type.uiLabel.copyWith(
                        fontSize: 12,
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ),
                ),
              ),
              if (filter != null)
                _catalog(edition, DailyWindowCatalog(edition), filter),
            ],
            if (edition.steps.isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              EditorialLiveStepLedger(
                thumbnailBuilder: ReadingThumbnail.new,
                key: Key('catchup_edition_ledger_${edition.id}'),
                phase: EditorialAiProgressPhase.completed,
                headline: edition.auditSummary.isNotEmpty
                    ? edition.auditSummary
                    : '本期执行轨迹',
                receiptSummary: edition.auditSummary.isNotEmpty
                    ? edition.auditSummary
                    : '已完成同步核验',
                steps: mapAiStepEntries(edition.steps),
                elapsedMs: edition.elapsedMs,
                initiallyExpanded: false,
                maxTimelineHeight: 280,
              ),
            ],
          ],
        ),
      );
    }

    final isUnseen =
        !isLiveStreaming &&
        widget.preOpenSeenUpToMs > 0 &&
        edition.toMs > widget.preOpenSeenUpToMs;
    final totalActive = edition.candidateCount > 0
        ? edition.candidateCount
        : edition.cards.length + edition.rest.length;

    final headerSummary = edition.brief != null
        ? '${dailyHourMinute(edition.fromMs)}–${dailyHourMinute(edition.toMs)}'
        : '${dailyHourMinute(edition.toMs)} · 覆盖 ${dailyHourMinute(edition.fromMs)}–${dailyHourMinute(edition.toMs)}'
              ' · $totalActive 帖有新回复 · AI 精读 ${edition.cards.length} 帖';
    // Partition cards into: following, topics, standalone (for legacy card editions).
    final cardByTid = <String, CatchupCard>{
      for (final c in edition.cards) c.threadId: c,
    };
    final restByTid = <String, CatchupRestRow>{
      for (final r in edition.rest) r.threadId: r,
    };
    final topicTids = <String>{
      for (final tp in edition.topics) ...tp.threadIds,
    };

    final followingCards = edition.cards.where((c) => c.following).toList();
    final standaloneCards = edition.cards
        .where((c) => !c.following && !topicTids.contains(c.threadId))
        .toList();
    final remainingRest = edition.rest
        .where((r) => !topicTids.contains(r.threadId))
        .toList();
    final restExpanded = _expandedRestEditions.contains(edition.id);
    final catalog = edition.brief != null && !isLiveStreaming
        ? DailyWindowCatalog(edition)
        : null;
    final active = _activeFilter(edition.id);
    final header = Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        if (edition.brief != null)
          Text(
            '${dailyHourMinute(edition.toMs)} 期',
            style: type.metaMono.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: tokens.inkPrimary,
            ),
          ),
        Text(
          headerSummary,
          style: type.metaMono.copyWith(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: tokens.inkSecondary,
          ),
        ),
        if (edition.brief?.isDelta == true)
          Text('续刊', style: type.metaMono.copyWith(color: tokens.inkSecondary)),
        if (isUnseen)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: tokens.accentAiSoft,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
              border: Border.all(color: tokens.accentAiBorder),
            ),
            child: Text(
              '未看',
              style: type.metaMono.copyWith(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: tokens.accentAi,
              ),
            ),
          ),
        if (edition.triageFellBack)
          Text(
            '本期未做议题聚合',
            style: type.metaMono.copyWith(
              fontSize: 10.5,
              color: tokens.inkMuted,
            ),
          ),
        if (widget.developerMode &&
            edition.runId != null &&
            widget.onInspectRunId != null)
          InkWell(
            onTap: () => widget.onInspectRunId!(edition.runId!),
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Text(
                'Trace ↗',
                style: type.metaMono.copyWith(
                  fontSize: 10.5,
                  color: tokens.accentAi,
                ),
              ),
            ),
          ),
        if (canCollapse)
          InkWell(
            key: Key('catchup_edition_collapse_${edition.id}'),
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
            onTap: () =>
                setState(() => _expandedOlderEditions.remove(edition.id)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Text(
                '收起 ▲',
                style: type.metaMono.copyWith(
                  fontSize: 10.5,
                  color: tokens.inkMuted,
                ),
              ),
            ),
          ),
      ],
    );

    return Column(
      key: Key('catchup_edition_${edition.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (catalog == null)
          header
        else
          LayoutBuilder(
            key: _anchors.putIfAbsent(edition.id, GlobalKey.new),
            builder: (context, box) {
              final toggle = _EditionToggle(
                edition: edition,
                count: catalog.count,
                selected: active != null,
                onChange: (show) => setState(() {
                  if (show) {
                    _openCatalogs.add(edition.id);
                  } else {
                    _openCatalogs.remove(edition.id);
                  }
                }),
              );
              if (box.maxWidth >= 520) {
                return Row(
                  children: [
                    Expanded(child: header),
                    const SizedBox(width: 6),
                    SizedBox(
                      width: box.maxWidth >= 600 ? 300 : 264,
                      child: toggle,
                    ),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [header, const SizedBox(height: 8), toggle],
              );
            },
          ),
        if (!isLiveStreaming && edition.steps.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          EditorialLiveStepLedger(
            thumbnailBuilder: ReadingThumbnail.new,
            key: Key('catchup_edition_ledger_${edition.id}'),
            phase: EditorialAiProgressPhase.completed,
            headline: edition.auditSummary.isNotEmpty
                ? edition.auditSummary
                : '本期执行轨迹',
            receiptSummary: edition.auditSummary.isNotEmpty
                ? edition.auditSummary
                : '已完成本期编排',
            steps: mapAiStepEntries(edition.steps),
            elapsedMs: edition.elapsedMs,
            initiallyExpanded: false,
            maxTimelineHeight: 280,
          ),
        ],
        if (edition.partial && !isLiveStreaming) ...<Widget>[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: tokens.bgSubtle,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(color: tokens.borderSubtle),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text(
                  '已停止 · 保留已完成 ${edition.cards.length} 张卡，未完成帖移至「其余」',
                  style: type.uiLabel.copyWith(
                    fontSize: 12,
                    color: tokens.inkSecondary,
                  ),
                ),
                EditorialButton(
                  key: Key('discard_partial_${edition.id}'),
                  label: '丢弃本期',
                  variant: EditorialButtonVariant.ghost,
                  compact: true,
                  onPressed: () => widget.onDiscardPartialEdition(edition.id),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (active != null && catalog != null)
          _catalog(edition, catalog, active)
        else if (edition.brief != null)
          DailyBriefEditionView(
            unfeaturedFresh: catalog?.unfeaturedFresh ?? 0,
            onShowFresh: () => _showFresh(edition),
            brief: edition.brief!,
            edition: edition,
            isStreaming: isLiveStreaming,
            activeStreamingSection: edition.streamingActiveSection,
            boardLabel: widget.boardLabel,
            onOpenThreadFloor: (tid, title, bid, floor, pid) {
              final reads = DailyReads.of(context);
              if (reads != null) {
                reads.open(
                  isLiveStreaming
                      ? DailyPeekContext(tid, title, bid, transient: true)
                      : DailyPeekContext.issue(edition, tid, title, bid),
                  floor,
                  pid,
                );
                return;
              }
              if (widget.onOpenThreadFloor != null) {
                widget.onOpenThreadFloor!(tid, title, bid, floor, pid);
              } else {
                widget.onOpenThread(tid, title, bid);
              }
            },
          ),

        // 1. Following ("你在追的")
        if (followingCards.isNotEmpty) ...<Widget>[
          _SectionRule(label: '你在追的 (${followingCards.length})'),
          const SizedBox(height: 8),
          for (var i = 0; i < followingCards.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: 10),
            _buildCardWidget(followingCards[i]),
          ],
          const SizedBox(height: 16),
        ],

        // 2. Topics (B-folding; following cards are shown in "你在追的" above)
        if (edition.topics.isNotEmpty) ...<Widget>[
          () {
            final groups =
                <
                      ({
                        CatchupTopic topic,
                        List<CatchupCard> cards,
                        List<CatchupRestRow> restRows,
                      })
                    >[
                      for (final tp in edition.topics)
                        (
                          topic: tp,
                          cards: <CatchupCard>[
                            for (final tid in tp.threadIds)
                              if (cardByTid.containsKey(tid) &&
                                  !cardByTid[tid]!.following)
                                cardByTid[tid]!,
                          ],
                          restRows: <CatchupRestRow>[
                            for (final tid in tp.threadIds)
                              if (!cardByTid.containsKey(tid) &&
                                  restByTid.containsKey(tid))
                                restByTid[tid]!,
                          ],
                        ),
                    ]
                    .where((g) => g.cards.isNotEmpty || g.restRows.isNotEmpty)
                    .toList();
            if (groups.isEmpty) return const SizedBox.shrink();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _SectionRule(label: '议题聚合 (${groups.length})'),
                const SizedBox(height: 8),
                for (var i = 0; i < groups.length; i++) ...<Widget>[
                  if (i > 0) const SizedBox(height: 10),
                  DailyTopicGroup(
                    topic: groups[i].topic,
                    cards: groups[i].cards,
                    restRows: groups[i].restRows,
                    boardLabel: widget.boardLabel,
                    dismissedCardIds: widget.dismissedCardIds,
                    focusedCardId: widget.focusedCardId,
                    developerMode: widget.developerMode,
                    currentMaxFloorByTid: widget.currentMaxFloorByTid,
                    invalidatedCardIds: widget.invalidatedCardIds,
                    regeneratingCardIds: widget.regeneratingCardIds,
                    onJumpFloor: widget.onJumpFloor,
                    onOpenThread: widget.onOpenThread,
                    onToggleDismiss: widget.onToggleDismiss,
                    onRegenerateCard: widget.onRegenerateCard,
                    onPreviewFloor: widget.onPreviewFloor,
                  ),
                ],
                const SizedBox(height: 16),
              ],
            );
          }(),
        ],
        // 3. Standalone cards
        if (standaloneCards.isNotEmpty) ...<Widget>[
          if (followingCards.isNotEmpty ||
              edition.topics.isNotEmpty) ...<Widget>[
            _SectionRule(label: '社区新进展 (${standaloneCards.length})'),
            const SizedBox(height: 8),
          ],
          for (var i = 0; i < standaloneCards.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: 10),
            _buildCardWidget(standaloneCards[i]),
          ],
          const SizedBox(height: 14),
        ],

        // 4. Rest N threads (collapsible, zero-token)
        if (edition.brief == null && remainingRest.isNotEmpty) ...<Widget>[
          Container(
            decoration: BoxDecoration(
              color: tokens.bgSurface,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(color: tokens.borderSubtle),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                InkWell(
                  key: Key('catchup_rest_toggle_${edition.id}'),
                  onTap: () => setState(() {
                    if (!restExpanded) {
                      _expandedRestEditions.add(edition.id);
                    } else {
                      _expandedRestEditions.remove(edition.id);
                    }
                  }),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            '其余 ${remainingRest.length} 帖（窗口内有新回复）',
                            style: type.uiLabel.copyWith(
                              fontSize: 12.5,
                              color: tokens.inkSecondary,
                            ),
                          ),
                        ),
                        Icon(
                          restExpanded
                              ? FLucideIcons.chevronUp
                              : FLucideIcons.chevronDown,
                          size: 14,
                          color: tokens.inkMuted,
                        ),
                      ],
                    ),
                  ),
                ),
                if (restExpanded) ...<Widget>[
                  Divider(height: 1, color: tokens.borderSubtle),
                  for (final row in remainingRest)
                    InkWell(
                      onTap: () => widget.onOpenThread(
                        row.threadId,
                        row.title,
                        row.boardId,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                row.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type.uiLabel.copyWith(
                                  fontSize: 12.5,
                                  color: tokens.inkPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              row.windowReplies != null
                                  ? '+${row.windowReplies} 回'
                                  : '有新回复',
                              style: type.metaMono.copyWith(
                                fontSize: 11,
                                color: tokens.accentPrimary,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              widget.boardLabel(row.boardId),
                              style: type.metaMono.copyWith(
                                fontSize: 10.5,
                                color: tokens.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],

        // Edition footer
        if (!isLiveStreaming)
          Text(
            '已追平到 ${dailyHourMinute(edition.toMs)}',
            style: type.metaMono.copyWith(fontSize: 11, color: tokens.inkMuted),
          ),
      ],
    );
  }

  Widget _buildCardWidget(CatchupCard card) {
    return DailyCatchupCard(
      card: card,
      boardName: widget.boardLabel(card.boardId),
      dismissed: widget.dismissedCardIds.contains(card.id),
      focused: widget.focusedCardId == card.id,
      developerMode: widget.developerMode,
      currentMaxFloor: widget.currentMaxFloorByTid[card.threadId],
      invalidated: widget.invalidatedCardIds.contains(card.id),
      regenerating: widget.regeneratingCardIds.contains(card.id),
      onJumpFloor: (f, pid) => widget.onJumpFloor(card, f, pid),
      onToggleDismiss: () => widget.onToggleDismiss(card),
      onRegenerate: widget.onRegenerateCard != null
          ? () => widget.onRegenerateCard!(card)
          : null,
      onPreviewFloor: widget.onPreviewFloor,
    );
  }

  Widget _buildLegacySection(DejavuThemeTokens tokens, DejavuTypography type) {
    return Container(
      key: const Key('daily_legacy_section'),
      decoration: BoxDecoration(
        color: tokens.bgSubtle,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          InkWell(
            key: const Key('daily_legacy_toggle'),
            onTap: () => setState(() => _legacyExpanded = !_legacyExpanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '旧版日报（只读 · ${widget.legacyEntries.length} 期）',
                      style: type.uiLabel.copyWith(
                        fontSize: 12.5,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ),
                  Icon(
                    _legacyExpanded
                        ? FLucideIcons.chevronUp
                        : FLucideIcons.chevronDown,
                    size: 14,
                    color: tokens.inkMuted,
                  ),
                ],
              ),
            ),
          ),
          if (_legacyExpanded) ...<Widget>[
            Divider(height: 1, color: tokens.borderSubtle),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (
                    var i = 0;
                    i < widget.legacyEntries.length;
                    i++
                  ) ...<Widget>[
                    if (i > 0) ...<Widget>[
                      const SizedBox(height: 12),
                      Divider(height: 1, color: tokens.borderSubtle),
                      const SizedBox(height: 12),
                    ],
                    Text(
                      widget.legacyEntries[i].windowLabel,
                      style: type.metaMono.copyWith(
                        fontSize: 11,
                        color: tokens.inkMuted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    AiEditorialMarkdownView(
                      markdown: widget.legacyEntries[i].markdown,
                      enableHoverPopover: false,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Keep the saved issue at the same screen position when a streamed header
/// above the viewport grows or shrinks. The draft itself scrolls normally.
class _CatchupHeader extends SingleChildRenderObjectWidget {
  const _CatchupHeader({required this.position, required super.child});

  final ScrollPosition? position;

  @override
  _RenderCatchupHeader createRenderObject(BuildContext context) =>
      _RenderCatchupHeader(position);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderCatchupHeader renderObject,
  ) {
    renderObject.position = position;
  }
}

class _RenderCatchupHeader extends RenderProxyBox {
  _RenderCatchupHeader(this.position);

  ScrollPosition? position;

  @override
  void performLayout() {
    final previous = hasSize ? size : null;
    super.performLayout();
    final scroll = position;
    if (scroll == null ||
        !scroll.hasPixels ||
        scroll.pixels <= 0 ||
        previous == null ||
        previous.width != size.width ||
        previous.height == size.height) {
      return;
    }
    final viewport = RenderAbstractViewport.maybeOf(this);
    if (viewport == null) return;
    final top = localToGlobal(Offset.zero, ancestor: viewport).dy;
    if (top + previous.height <= 0) {
      // Correct in the same layout pass, before the viewport clamps its offset.
      scroll.correctBy(size.height - previous.height);
    }
  }
}

class _SectionRule extends StatelessWidget {
  const _SectionRule({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Row(
      children: <Widget>[
        Text(
          label,
          style: type.metaMono.copyWith(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: tokens.inkSecondary,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(child: Divider(height: 1, color: tokens.borderSubtle)),
      ],
    );
  }
}

class _EditionToggle extends StatelessWidget {
  const _EditionToggle({
    required this.edition,
    required this.count,
    required this.selected,
    required this.onChange,
  });
  final CatchupEdition edition;
  final int count;
  final bool selected;
  final ValueChanged<bool> onChange;
  @override
  Widget build(BuildContext context) {
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final summary = edition.newThreadCount > 0
        ? '${edition.newThreadCount}新·${edition.repliedThreadCount}回'
        : '${edition.candidateCount > 0 ? edition.candidateCount : count}帖';
    final radius = BorderRadius.circular(DejavuThemeTokens.rXs);
    final minimumHeight = DejavuLayoutProfile.of(context).isDesktopPlatform
        ? 34.0
        : 44.0;
    Widget segment(bool show) {
      final active = show == selected;
      final ink = active ? (show ? t.inkPrimary : t.accentAi) : t.inkSecondary;
      return Expanded(
        child: Semantics(
          selected: active,
          button: true,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: Key('daily_${show ? "catalog" : "editor"}_${edition.id}'),
              borderRadius: radius,
              onTap: () => onChange(show),
              child: Container(
                alignment: Alignment.center,
                constraints: BoxConstraints(minHeight: minimumHeight),
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  runSpacing: 2,
                  children: [
                    Text(
                      show ? '窗内全貌' : '✦ 总编简报',
                      style: type.uiLabel.copyWith(
                        fontSize: 12.5,
                        color: ink,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                    if (show)
                      Text(
                        summary,
                        style: type.metaMono.copyWith(
                          fontSize: 11,
                          color: active ? t.inkSecondary : t.inkMuted,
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

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: t.bgSubtle,
        border: Border.all(color: t.borderSubtle),
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: AnimatedAlign(
              alignment: selected
                  ? AlignmentDirectional.centerEnd
                  : AlignmentDirectional.centerStart,
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : DejavuMotion.micro(context),
              curve: DejavuMotion.microCurve,
              child: FractionallySizedBox(
                widthFactor: .5,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: t.bgSurface,
                    borderRadius: radius,
                  ),
                ),
              ),
            ),
          ),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [segment(false), segment(true)],
            ),
          ),
        ],
      ),
    );
  }
}

class DailyActivityText extends StatelessWidget {
  const DailyActivityText({
    required this.newCount,
    required this.repliedCount,
    required this.lastEditionToMs,
    required this.nowMs,
    super.key,
  });
  final int newCount, repliedCount, nowMs;
  final int? lastEditionToMs;
  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final last = lastEditionToMs;
    final hm = last == null ? '今天 00:00' : dailyHourMinute(last);
    final prefix = '自 $hm${last == null ? "" : " 上次追平"}';
    final style = type.uiLabel.copyWith(
      fontSize: 12.5,
      color: tokens.inkSecondary,
    );
    if (newCount + repliedCount == 0) {
      return Text(
        last != null && nowMs >= last && nowMs - last < 60000
            ? '已是最新（$hm）'
            : '$prefix · 点击同步最新动态',
        style: style,
      );
    }
    TextSpan numSpan(int n, Color color) => TextSpan(
      text: '$n',
      style: type.metaMono.copyWith(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        color: color,
      ),
    );
    TextSpan summary(String separator) => TextSpan(
      text: '$prefix · 本地已知$separator',
      style: style,
      children: [
        if (newCount > 0) ...[
          numSpan(newCount, tokens.accentPrimary),
          const TextSpan(text: ' 篇新发表'),
        ],
        if (newCount > 0 && repliedCount > 0) const TextSpan(text: ' · '),
        if (repliedCount > 0) ...[
          numSpan(repliedCount, tokens.inkPrimary),
          const TextSpan(text: ' 帖有新回复'),
        ],
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final inline = summary(' ');
        final width = TextPainter.computeWidth(
          text: inline,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        );
        // Keep the two counts together instead of splitting a number from its label.
        return Text.rich(
          width <= constraints.maxWidth ? inline : summary('\n'),
        );
      },
    );
  }
}
