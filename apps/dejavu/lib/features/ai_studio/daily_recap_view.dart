import 'dart:math' as math;

import 'package:ai_core/ai_core.dart';
import 'package:forum_core/forum_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import 'ai_studio_ui_bridge.dart';
import 'daily_reading.dart';
import 'daily_streaming.dart';

final class PastDayLocalStats {
  const PastDayLocalStats({
    required this.footprints,
    required this.afterActivityCount,
    required this.sameBoardActiveCount,
  });

  final List<AgentDailyFootprintDetail> footprints;
  final int afterActivityCount;
  final int sameBoardActiveCount;
}

/// Renders a past day's frozen "回顾" tab (§8.3).
class DailyRecapView extends StatelessWidget {
  const DailyRecapView({
    required this.dateKey,
    required this.recap,
    required this.localStats,
    this.streamingRecap,
    this.streamingActiveSection,
    required this.running,
    required this.stageProgress,
    this.stepLedger,
    this.elapsedMs = 0,
    required this.boardLabel,
    required this.onGenerateRecap,
    required this.onStopRecap,
    this.onSkipTool,
    required this.onJumpThread,
    this.onResolveDreamProposal,
    super.key,
  });
  final String dateKey;
  final DayRecap? recap;
  final DayRecap? streamingRecap;
  final String? streamingActiveSection;
  bool _writing(Set<String> sections) =>
      running && sections.contains(streamingActiveSection);
  final PastDayLocalStats localStats;
  final bool running;
  final AiStageProgress? stageProgress;
  final AiStepLedgerSnapshot? stepLedger;
  final int elapsedMs;
  final String Function(String boardId) boardLabel;
  final VoidCallback onGenerateRecap;
  final VoidCallback onStopRecap;
  final void Function(String toolName)? onSkipTool;
  final void Function(
    String threadId,
    String title,
    String boardId,
    int? floor,
    String? postId,
  )
  onJumpThread;
  final void Function(String proposalId, bool accept)? onResolveDreamProposal;

  static String _hm(int ms) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
    return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _confirmRegenerate(BuildContext context) async {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final confirmed = await showEditorialAdaptiveSheet<bool>(
      context: context,
      builder: (ctx, _) => EditorialSheetContainer(
        title: '重新生成日终回顾？',
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '将基于 $dateKey 的阅读足迹与同版块讨论重新生成回顾。若新生成失败，会保留当前已冻结版本。',
                style: type.uiLabel.copyWith(
                  fontSize: 13,
                  height: 1.5,
                  color: tokens.inkSecondary,
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.end,
                children: <Widget>[
                  EditorialButton(
                    label: '取消',
                    variant: EditorialButtonVariant.subtle,
                    compact: true,
                    onPressed: () => Navigator.of(ctx).pop(false),
                  ),
                  EditorialButton(
                    key: const Key('confirm_regen_recap_btn'),
                    label: '确认重新生成',
                    variant: EditorialButtonVariant.primary,
                    compact: true,
                    onPressed: () => Navigator.of(ctx).pop(true),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed == true && context.mounted) {
      onGenerateRecap();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    if (running && streamingRecap == null) {
      return _buildRunningLedger('整理当日足迹');
    }
    final visible = running ? streamingRecap : recap;
    if (visible == null) {
      return _buildUngenerated(context, tokens, type);
    }
    return _buildRecap(context, tokens, type, visible);
  }

  Widget _buildRunningLedger(String fallbackTitle) {
    final p = stageProgress;
    final snap = stepLedger;
    final steps = snap != null && snap.steps.isNotEmpty
        ? mapAiStepEntries(snap.steps)
        : <EditorialLiveStep>[
            EditorialLiveStep(
              id: 'stage_${p?.stepIndex ?? 1}',
              title: p?.title ?? fallbackTitle,
              detail: p?.detail,
              status: EditorialStepStatus.running,
            ),
          ];
    final headline = snap?.headline?.trim().isNotEmpty == true
        ? snap!.headline!
        : (p?.title ?? fallbackTitle);
    return EditorialLiveStepLedger(
      key: const Key('daily_recap_progress_card'),
      phase: snap != null
          ? mapAiRunPhase(snap.phase)
          : EditorialAiProgressPhase.tooling,
      headline: headline,
      steps: steps,
      elapsedMs: elapsedMs > 0 ? elapsedMs : (snap?.elapsedMs ?? 0),
      effortLabel: snap?.effortLabel,
      maxTimelineHeight: 280,
      onSkipTool: onSkipTool,
      onStop: onStopRecap,
    );
  }

  Widget _buildUngenerated(
    BuildContext context,
    DejavuThemeTokens tokens,
    DejavuTypography type,
  ) {
    return Column(
      key: Key('daily_recap_ungenerated_$dateKey'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: tokens.bgSurface,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
            border: Border.all(color: tokens.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '读了 ${localStats.footprints.length} 帖；'
                '${localStats.afterActivityCount} 帖在你走后有新楼；'
                '同版块 ${localStats.sameBoardActiveCount} 帖当天有讨论',
                style: type.uiLabel.copyWith(
                  fontSize: 13.5,
                  height: 1.5,
                  color: tokens.inkPrimary,
                ),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: EditorialButton(
                  key: const Key('daily_recap_generate_btn'),
                  label: '生成回顾',
                  icon: FLucideIcons.sparkles,
                  variant: EditorialButtonVariant.primary,
                  compact: true,
                  onPressed: onGenerateRecap,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        DailySectionRule(label: '原始足迹 (${localStats.footprints.length})'),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: tokens.bgSurface,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
            border: Border.all(color: tokens.borderSubtle),
          ),
          child: Column(
            children: <Widget>[
              for (
                var i = 0;
                i < localStats.footprints.length;
                i++
              ) ...<Widget>[
                if (i > 0) Divider(height: 1, color: tokens.borderSubtle),
                InkWell(
                  onTap: () => onJumpThread(
                    localStats.footprints[i].threadId,
                    localStats.footprints[i].title,
                    localStats.footprints[i].boardId,
                    null,
                    localStats.footprints[i].lastReadPostId,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    child: Row(
                      children: <Widget>[
                        Text(
                          _hm(localStats.footprints[i].firstOpenedAtMs),
                          style: type.metaMono.copyWith(
                            fontSize: 11,
                            color: tokens.inkMuted,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            localStats.footprints[i].title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: type.uiLabel.copyWith(
                              fontSize: 13,
                              color:
                                  DailyReads.caught(
                                    context,
                                    localStats.footprints[i].threadId,
                                  )
                                  ? tokens.inkSecondary
                                  : tokens.inkPrimary,
                            ),
                          ),
                        ),
                        if (DailyReads.caught(
                          context,
                          localStats.footprints[i].threadId,
                        ))
                          const ReadCheck(),
                        const SizedBox(width: 8),
                        Text(
                          boardLabel(localStats.footprints[i].boardId),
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
      ],
    );
  }

  Widget _buildRecap(
    BuildContext context,
    DejavuThemeTokens tokens,
    DejavuTypography type,
    DayRecap recap,
  ) {
    final shortDate = dateKey.length >= 10 ? dateKey.substring(5) : dateKey;
    return Column(
      key: Key('daily_recap_${running ? 'streaming' : 'frozen'}_$dateKey'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (running) ...<Widget>[
          _buildRunningLedger('正在重新生成回顾'),
          const SizedBox(height: 16),
        ] else if (recap.steps.isNotEmpty) ...<Widget>[
          EditorialLiveStepLedger(
            key: Key('daily_recap_ledger_$dateKey'),
            phase: EditorialAiProgressPhase.completed,
            headline: recap.auditSummary.isNotEmpty
                ? recap.auditSummary
                : '本期回顾执行轨迹',
            receiptSummary: recap.auditSummary.isNotEmpty
                ? recap.auditSummary
                : '已完成日终回顾',
            steps: mapAiStepEntries(recap.steps),
            elapsedMs: recap.elapsedMs,
            initiallyExpanded: false,
            maxTimelineHeight: 280,
          ),
          const SizedBox(height: 12),
        ],
        // 1. Journal essay (Plan 2) or legacy day_line + 24h rhythm histogram
        if (recap.journalTitle.isNotEmpty ||
            recap.hasJournal ||
            recap.dayLine.isNotEmpty)
          DailyInk(
            active: _writing(const {
              'diary',
              'diary_title',
              'journal_title',
              'journal_prose',
              'day_line',
            }),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: tokens.bgSurface,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
                border: Border.all(color: tokens.borderSubtle),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.only(left: 11),
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(color: tokens.accentAi, width: 2),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: <Widget>[
                            Text(
                              (running || recap.hasJournal)
                                  ? '✦ 昨日手账'
                                  : '✦ 当日阅读轨迹',
                              style: type.metaMono.copyWith(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: tokens.accentAi,
                              ),
                            ),
                            if (recap.deepReadCount > 0 ||
                                recap.bouncedReadCount > 0)
                              Text(
                                '深读 ${recap.deepReadCount} 帖${recap.bouncedReadCount > 0 ? ' · 已滤 ${recap.bouncedReadCount} 条秒关' : ''}',
                                style: type.metaMono.copyWith(
                                  fontSize: 10.5,
                                  color: tokens.inkMuted,
                                ),
                              ),
                          ],
                        ),
                        if (recap.journalTitle.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 4),
                          Text(
                            recap.journalTitle,
                            style: type.feedTitle.copyWith(
                              fontSize: 16.5,
                              height: 1.35,
                              color: tokens.inkPrimary,
                            ),
                          ),
                        ],
                        const SizedBox(height: 5),
                        if (recap.hasJournal || recap.dayLine.isNotEmpty)
                          _RecapInlineCitedText(
                            caret:
                                _writing(const {'journal_prose', 'diary'}) ||
                                (!recap.hasJournal &&
                                    _writing(const {'day_line'})),
                            text: recap.hasJournal
                                ? recap.journalProse
                                : recap.dayLine,
                            baseStyle: type.readingBody.copyWith(
                              fontSize: 14.5,
                              height: 1.65,
                              color: tokens.inkPrimary,
                            ),
                            recap: recap,
                            showThreadContext: true,
                            onJumpThread: onJumpThread,
                          ),
                        if (recap.hasJournal &&
                            recap.dayLine.isNotEmpty &&
                            recap.dayLine != recap.journalTitle &&
                            recap.dayLine != recap.journalProse) ...[
                          const SizedBox(height: 7),
                          _RecapInlineCitedText(
                            text: recap.dayLine,
                            caret: _writing(const {'day_line'}),
                            baseStyle: type.uiLabel.copyWith(
                              color: tokens.inkSecondary,
                              height: 1.5,
                            ),
                            recap: recap,
                            showThreadContext: true,
                            onJumpThread: onJumpThread,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (recap.hourlyReadCounts.length == 24) ...<Widget>[
                    const SizedBox(height: 12),
                    Divider(height: 1, color: tokens.borderSubtle),
                    const SizedBox(height: 10),
                    _RecapRhythmHistogram(hourlyCounts: recap.hourlyReadCounts),
                  ],
                ],
              ),
            ),
          ),
        // 2. Real closures ("你走后的真正结局", Plan 1)
        if (recap.readUpdates.isNotEmpty) ...<Widget>[
          const SizedBox(height: 18),
          DailySectionRule(label: '你走后的真正结局 (${recap.readUpdates.length})'),
          const SizedBox(height: 8),
          for (var i = 0; i < recap.readUpdates.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: 10),
            DailyInk(
              active:
                  _writing(const {'closures', 'read_updates'}) &&
                  i == recap.readUpdates.length - 1,
              child: _buildReadUpdateCard(
                context,
                tokens,
                type,
                recap.readUpdates[i],
                recap,
              ),
            ),
          ],
        ],
        if (recap.quietReads.isNotEmpty) ...<Widget>[
          const SizedBox(height: 18),
          DailySectionRule(label: '安静的足迹 (${recap.quietReads.length})'),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: tokens.bgSurface,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(color: tokens.borderSubtle),
            ),
            child: Column(
              children: <Widget>[
                for (var i = 0; i < recap.quietReads.length; i++) ...<Widget>[
                  if (i > 0) Divider(height: 1, color: tokens.borderSubtle),
                  InkWell(
                    onTap: () => onJumpThread(
                      recap.quietReads[i].threadId,
                      recap.quietReads[i].title,
                      recap.quietReads[i].boardId,
                      recap.quietReads[i].readCursorFloor,
                      recap.quietReads[i].lastReadPostId,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              recap.quietReads[i].title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: type.uiLabel.copyWith(
                                fontSize: 12.5,
                                color: tokens.inkSecondary,
                              ),
                            ),
                          ),
                          if (DailyReads.caught(
                            context,
                            recap.quietReads[i].threadId,
                          ))
                            const ReadCheck(),
                          const SizedBox(width: 8),
                          Text(
                            recap.quietReads[i].afterReplies > 0
                                ? '+${recap.quietReads[i].afterReplies} 回'
                                : '无新回复',
                            style: type.metaMono.copyWith(
                              fontSize: 11,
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
        ],

        // 4. Missed ("你错过的", D4 footprint-boards only, D5 cardSeen badge)
        // 4. Missed ("值得补看", Plan 1 with serendipity slot)
        if (recap.missed.isNotEmpty) ...<Widget>[
          const SizedBox(height: 18),
          DailySectionRule(label: '值得补看 (${recap.missed.length})'),
          const SizedBox(height: 8),
          for (var i = 0; i < recap.missed.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: 10),
            DailyInk(
              active:
                  _writing(const {'worth_picking_up', 'missed'}) &&
                  i == recap.missed.length - 1,
              child: _buildMissedCard(
                context,
                tokens,
                type,
                recap.missed[i],
                recap,
              ),
            ),
          ],
        ],
        if (recap.tomorrow.isNotEmpty) ...<Widget>[
          const SizedBox(height: 18),
          DailySectionRule(label: '未完待续 (${recap.tomorrow.length})'),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: tokens.bgSurface,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(color: tokens.borderSubtle),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (var i = 0; i < recap.tomorrow.length; i++) ...<Widget>[
                  if (i > 0) const SizedBox(height: 8),
                  InkWell(
                    onTap: () {
                      final t = recap.tomorrow[i];
                      final pid = t.jumpToFloor != null
                          ? t.postIdByFloor[t.jumpToFloor!]
                          : null;
                      onJumpThread(
                        t.threadId,
                        t.title,
                        t.boardId,
                        t.jumpToFloor,
                        pid,
                      );
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          recap.tomorrow[i].title,
                          style: type.uiLabel.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color:
                                DailyReads.caught(
                                  context,
                                  recap.tomorrow[i].threadId,
                                )
                                ? tokens.inkSecondary
                                : tokens.inkPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        _RecapInlineCitedText(
                          text: recap.tomorrow[i].text,
                          baseStyle: type.uiLabel.copyWith(
                            fontSize: 12.5,
                            color: tokens.inkSecondary,
                          ),
                          recap: recap,
                          onJumpThread: onJumpThread,
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],

        // 5.5 Semi-automatic Dreaming memory proposals (Plan 1)
        if (!running && recap.dreamProposals.isNotEmpty) ...<Widget>[
          const SizedBox(height: 18),
          DailySectionRule(label: '✦ 做梦记忆提议 (${recap.dreamProposals.length})'),
          const SizedBox(height: 8),
          Container(
            key: const Key('daily_recap_dream_proposals'),
            decoration: BoxDecoration(
              color: tokens.bgSurface,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
              border: Border.all(color: tokens.accentAiBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (
                  var i = 0;
                  i < recap.dreamProposals.length;
                  i++
                ) ...<Widget>[
                  if (i > 0) Divider(height: 1, color: tokens.borderSubtle),
                  _buildDreamProposalRow(tokens, type, recap.dreamProposals[i]),
                ],
              ],
            ),
          ),
        ],

        if (running)
          const DailyContinuation()
        else ...[
          // 6. Frozen footer + editorial overflow regenerate
          const SizedBox(height: 18),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '$shortDate · 已冻结 · 生成于 ${_hm(recap.generatedAtMs)}',
                  style: type.metaMono.copyWith(
                    fontSize: 11,
                    color: tokens.inkMuted,
                  ),
                ),
              ),
              Builder(
                builder: (btnCtx) => InkWell(
                  key: const Key('daily_recap_overflow_menu'),
                  onTap: () => _openRecapOverflowMenu(btnCtx),
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Icon(
                      FLucideIcons.ellipsis,
                      size: 15,
                      color: tokens.inkMuted,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Future<void> _openRecapOverflowMenu(BuildContext context) async {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final anchor = editorialAnchorRectFromContext(context);
    final profile = DejavuLayoutProfile.of(context);
    final isCompact =
        !profile.usesMasterDetail || profile.prefersFullscreenCompactModals;

    Widget menuBody(BuildContext ctx) {
      return InkWell(
        key: const Key('daily_recap_menu_regen'),
        onTap: running ? null : () => Navigator.of(ctx).pop(true),
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Row(
            children: <Widget>[
              Icon(
                FLucideIcons.refreshCw,
                size: 14,
                color: running ? tokens.inkMuted : tokens.inkPrimary,
              ),
              const SizedBox(width: 8),
              Text(
                '重新生成',
                style: type.uiLabel.copyWith(
                  color: running ? tokens.inkMuted : tokens.inkPrimary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Finish popping the menu before pushing confirmation. maybePop is
    // asynchronous and a newly pushed route can leave its barrier behind.
    final bool? regenerate;
    if (isCompact || anchor == null) {
      regenerate = await showEditorialAdaptiveSheet<bool>(
        context: context,
        builder: (ctx, _) => EditorialSheetContainer(
          title: '回顾选项',
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
            child: menuBody(ctx),
          ),
        ),
      );
    } else {
      regenerate = await showEditorialAnchoredPopover<bool>(
        context: context,
        anchorRect: anchor,
        width: 176,
        padding: const EdgeInsets.all(6),
        builder: (ctx, _) => menuBody(ctx),
      );
    }
    if (regenerate == true && context.mounted) {
      await _confirmRegenerate(context);
    }
  }

  Widget _buildReadUpdateCard(
    BuildContext context,
    DejavuThemeTokens tokens,
    DejavuTypography type,
    RecapReadUpdate item,
    DayRecap recap,
  ) {
    final read = DailyReads.caught(context, item.threadId);
    final jumpFloor = item.jumpToFloor;
    final jumpPostId = jumpFloor != null ? item.postIdByFloor[jumpFloor] : null;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            item.title,
            style: type.feedTitle.copyWith(
              fontSize: 15.5,
              color: read ? tokens.inkSecondary : tokens.inkPrimary,
            ),
          ),
          const SizedBox(height: 5),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              if (item.afterReplies > 0)
                Text(
                  '读后 +${item.afterReplies} 回',
                  style: type.metaMono.copyWith(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: tokens.accentPrimary,
                  ),
                ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                  border: Border.all(
                    color: item.verdict == 'substantive'
                        ? tokens.accentPrimary
                        : tokens.borderSubtle,
                  ),
                ),
                child: Text(
                  item.badge.isNotEmpty
                      ? item.badge
                      : (item.verdict == 'substantive' ? '实质进展' : '观点为主'),
                  style: type.metaMono.copyWith(
                    fontSize: 10.5,
                    color: item.verdict == 'substantive'
                        ? tokens.accentPrimary
                        : tokens.inkSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.only(left: 10),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(color: tokens.accentAi, width: 2),
              ),
            ),
            child: _RecapInlineCitedText(
              text: item.after,
              baseStyle: type.readingBody.copyWith(
                fontSize: 14,
                height: 1.55,
                color: tokens.inkPrimary,
              ),
              recap: recap,
              onJumpThread: onJumpThread,
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: EditorialButton(
              label: jumpFloor != null ? '从 #$jumpFloor 读起' : '打开原帖',
              icon: FLucideIcons.arrowUpRight,
              variant: EditorialButtonVariant.primary,
              compact: true,
              onPressed: () => onJumpThread(
                item.threadId,
                item.title,
                item.boardId,
                jumpFloor,
                jumpPostId,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMissedCard(
    BuildContext context,
    DejavuThemeTokens tokens,
    DejavuTypography type,
    RecapMissedItem item,
    DayRecap recap,
  ) {
    final read = DailyReads.caught(context, item.threadId);
    final jumpFloor = item.jumpToFloor;
    final jumpPostId = jumpFloor != null ? item.postIdByFloor[jumpFloor] : null;
    final interactive =
        !running && item.isSerendipity && DailyReads.of(context) != null;
    Widget body({required Widget child}) {
      final key = Key('recap_missed_${item.threadId}');
      if (interactive) {
        return SerendipityPaper(
          item.threadId,
          key: key,
          child: Padding(padding: const EdgeInsets.all(14), child: child),
        );
      }
      return Container(
        key: key,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: tokens.bgSurface,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
          border: Border.all(
            color: item.isSerendipity
                ? tokens.accentAiBorder
                : tokens.borderSubtle,
          ),
        ),
        child: child,
      );
    }

    return body(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            item.title,
            style: type.feedTitle.copyWith(
              fontSize: 15.5,
              color: read ? tokens.inkSecondary : tokens.inkPrimary,
            ),
          ),
          const SizedBox(height: 5),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _RecapPill(
                    label: item.isSerendipity ? '破茧惊喜' : '精准延伸',
                    color: item.isSerendipity
                        ? tokens.accentAi
                        : tokens.accentPrimary,
                    borderColor: item.isSerendipity
                        ? tokens.accentAiBorder
                        : tokens.accentPrimary,
                  ),
                  const SizedBox(width: 5),
                  DailyReadSlot(read),
                ],
              ),
              Text(
                item.dayReplies != null
                    ? '当日 +${item.dayReplies} 回'
                    : '${item.replyCount} 回',
                style: type.metaMono.copyWith(
                  fontSize: 11,
                  color: tokens.accentPrimary,
                ),
              ),
              Text(
                boardLabel(item.boardId),
                style: type.metaMono.copyWith(
                  fontSize: 11,
                  color: tokens.inkMuted,
                ),
              ),
              if (item.evidence == 'title_only')
                _RecapPill(
                  label: '仅据标题',
                  color: tokens.inkMuted,
                  borderColor: tokens.borderSubtle,
                ),
              if (item.cardSeen)
                _RecapPill(
                  label: '看过 AI 卡片',
                  color: tokens.accentAi,
                  borderColor: tokens.accentAiBorder,
                ),
            ],
          ),
          if (item.why.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            _RecapInlineCitedText(
              text: item.why,
              baseStyle: type.uiLabel.copyWith(
                fontSize: 13,
                color: tokens.accentAi,
                fontWeight: FontWeight.w500,
              ),
              recap: recap,
              onJumpThread: onJumpThread,
            ),
          ],
          if (item.angle.isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            _RecapInlineCitedText(
              text: item.angle,
              baseStyle: type.readingBody.copyWith(
                fontSize: 13.5,
                height: 1.5,
                color: tokens.inkSecondary,
              ),
              recap: recap,
              onJumpThread: onJumpThread,
            ),
          ],
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: EditorialButton(
              label: jumpFloor != null ? '从 #$jumpFloor 读起' : '打开原帖',
              icon: FLucideIcons.arrowUpRight,
              variant: EditorialButtonVariant.subtle,
              compact: true,
              onPressed: () => onJumpThread(
                item.threadId,
                item.title,
                item.boardId,
                jumpFloor,
                jumpPostId,
              ),
            ),
          ),
          if (interactive)
            EditorialSerendipityFootBar(
              DailyPeekContext(
                item.threadId,
                item.title,
                item.boardId,
                origin: ReadOrigin.dailySerendipity,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDreamProposalRow(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    MemoryDreamProposal proposal,
  ) {
    final actionTitle = switch (proposal.action) {
      'reinforce_interest' => '强化长期关注',
      'add_exploration' => '加入破茧方向',
      _ => '记入近期课题（${proposal.ttlDays}天TTL）',
    };
    return Padding(
      key: Key('dream_proposal_${proposal.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '$actionTitle：${proposal.label}',
            style: type.uiLabel.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: proposal.isDismissed ? tokens.inkMuted : tokens.inkPrimary,
              decoration: proposal.isDismissed
                  ? TextDecoration.lineThrough
                  : null,
            ),
          ),
          if (proposal.because.isNotEmpty) ...<Widget>[
            const SizedBox(height: 3),
            Text(
              '依据：${proposal.because}',
              style: type.metaMono.copyWith(
                fontSize: 11,
                color: tokens.inkMuted,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              if (proposal.isAccepted)
                _RecapPill(
                  label: '✓ 已记入',
                  color: tokens.accentAi,
                  borderColor: tokens.accentAiBorder,
                )
              else if (proposal.isDismissed)
                Text(
                  '已忽略',
                  style: type.metaMono.copyWith(
                    fontSize: 11,
                    color: tokens.inkMuted,
                  ),
                )
              else ...<Widget>[
                EditorialButton(
                  key: Key('dream_proposal_accept_${proposal.id}'),
                  label: '记住',
                  variant: EditorialButtonVariant.ai,
                  compact: true,
                  onPressed: onResolveDreamProposal == null
                      ? null
                      : () => onResolveDreamProposal!(proposal.id, true),
                ),
                EditorialButton(
                  key: Key('dream_proposal_dismiss_${proposal.id}'),
                  label: '忽略',
                  variant: EditorialButtonVariant.ghost,
                  compact: true,
                  onPressed: onResolveDreamProposal == null
                      ? null
                      : () => onResolveDreamProposal!(proposal.id, false),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _RecapRhythmHistogram extends StatelessWidget {
  const _RecapRhythmHistogram({required this.hourlyCounts});

  final List<int> hourlyCounts;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final maxCount = hourlyCounts.fold<int>(0, math.max);
    int? peakHour;
    if (maxCount > 0) {
      for (var h = 0; h < 24; h++) {
        if (hourlyCounts[h] == maxCount) {
          peakHour = h;
          break;
        }
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                '24h 阅读节律',
                style: type.metaMono.copyWith(
                  fontSize: 10.5,
                  color: tokens.inkMuted,
                ),
              ),
            ),
            if (peakHour != null)
              Text(
                '峰值 ${peakHour.toString().padLeft(2, '0')}:00',
                style: type.metaMono.copyWith(
                  fontSize: 10.5,
                  color: tokens.accentPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 28,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              for (var h = 0; h < 24; h++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 0.75),
                    child: Container(
                      height: maxCount == 0
                          ? 2
                          : math.max(2, 26.0 * (hourlyCounts[h] / maxCount)),
                      decoration: BoxDecoration(
                        color: hourlyCounts[h] == 0
                            ? tokens.borderSubtle
                            : (h == peakHour
                                  ? tokens.accentPrimary
                                  : tokens.accentAi.withValues(alpha: 0.65)),
                        borderRadius: BorderRadius.circular(1.5),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RecapPill extends StatelessWidget {
  const _RecapPill({
    required this.label,
    required this.color,
    required this.borderColor,
  });

  final String label;
  final Color color;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    final type = DejavuTypography.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
        border: Border.all(color: borderColor),
      ),
      child: Text(
        label,
        style: type.metaMono.copyWith(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

final RegExp _recapInlineTokenRegex = RegExp(r'\[([RM]\d+)(?:#(\d+)楼?)?\]');

/// Renders recap prose turning `[R3#22]` / `[M5#10]` / `[R3]` tokens into
/// compact clickable editorial citation chips (§8.3).
class _RecapInlineCitedText extends StatelessWidget {
  const _RecapInlineCitedText({
    required this.text,
    required this.baseStyle,
    required this.recap,
    required this.onJumpThread,
    this.showThreadContext = false,
    this.caret = false,
  });

  final String text;
  final TextStyle baseStyle;
  final DayRecap recap;
  final bool showThreadContext;
  final bool caret;
  final void Function(
    String threadId,
    String title,
    String boardId,
    int? floor,
    String? postId,
  )
  onJumpThread;
  ({String threadId, String title, String boardId, String? postId})?
  _resolveRef(String ref, int? floor) {
    for (final u in recap.readUpdates) {
      if (u.ref == ref) {
        return (
          threadId: u.threadId,
          title: u.title,
          boardId: u.boardId,
          postId: floor != null ? u.postIdByFloor[floor] : null,
        );
      }
    }
    for (final q in recap.quietReads) {
      if (q.ref.isNotEmpty && q.ref == ref) {
        return (
          threadId: q.threadId,
          title: q.title,
          boardId: q.boardId,
          postId: q.lastReadPostId,
        );
      }
    }
    for (final m in recap.missed) {
      if (m.ref == ref) {
        return (
          threadId: m.threadId,
          title: m.title,
          boardId: m.boardId,
          postId: floor != null ? m.postIdByFloor[floor] : null,
        );
      }
    }
    for (final t in recap.tomorrow) {
      if (t.ref == ref) {
        return (
          threadId: t.threadId,
          title: t.title,
          boardId: t.boardId,
          postId: floor != null ? t.postIdByFloor[floor] : null,
        );
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final text = stripTrailingIncompleteCitation(this.text);
    final matches = _recapInlineTokenRegex.allMatches(text).toList();
    if (matches.isEmpty && !caret) {
      return Text(text, style: baseStyle);
    }
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final m in matches) {
      if (m.start > cursor) {
        spans.add(
          TextSpan(text: text.substring(cursor, m.start), style: baseStyle),
        );
      }
      final ref = m[1]!.toUpperCase();
      final floor = m[2] != null ? int.tryParse(m[2]!) : null;
      final target = _resolveRef(ref, floor);
      final code = floor != null
          ? (showThreadContext ? '$ref#$floor' : '#$floor')
          : '¶ $ref';
      // The journal may arrive before the row that resolves this citation.
      if (target != null) {
        final cleanTitle = target.title.replaceAll(RegExp(r'\s+'), ' ').trim();
        final runes = cleanTitle.runes.toList();
        final shortCtx = showThreadContext
            ? (runes.length <= 10
                  ? cleanTitle
                  : '${String.fromCharCodes(runes.take(10))}…')
            : null;
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: AiCitationChip(
                muted: DailyReads.caught(context, target.threadId),
                label: floor != null ? '#$floor' : ref,
                voice: EditorialCitationVoice.thread,
                code: code,
                contextLabel: shortCtx,
                previewTooltip: floor != null
                    ? '${target.title} · #$floor（点击速览）'
                    : '${target.title}（点击速览）',
                onTap: () => onJumpThread(
                  target.threadId,
                  target.title,
                  target.boardId,
                  floor,
                  target.postId,
                ),
              ),
            ),
          ),
        );
      }
      cursor = m.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor), style: baseStyle));
    }
    if (caret) spans.add(dailyCaret);
    return Text.rich(TextSpan(children: spans));
  }
}
