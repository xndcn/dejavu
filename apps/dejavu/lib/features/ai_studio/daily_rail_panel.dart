import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import 'daily_reading.dart';
import 'daily_window_catalog.dart';

/// Expanded (`>= 1200px`) right-hand 276px panel: 「本期依据」 (§8.4).
///
/// Displays transparent run provenance: window, synced boards, candidate count,
/// card count, cache hits, token usage, triage fallback status, and developer
/// trace shortcut.
class DailyRailPanel extends StatelessWidget {
  const DailyRailPanel({
    required this.latestEdition,
    required this.recap,
    required this.boardLabel,
    required this.developerMode,
    this.preferRecap = false,
    this.streaming = false,
    this.inSheet = false,
    this.onInspectRunId,
    this.onShowFresh,
    this.onOpenFresh,
    super.key,
  });

  final CatchupEdition? latestEdition;
  final VoidCallback? onShowFresh;
  final ValueChanged<CatchupRestRow>? onOpenFresh;
  final DayRecap? recap;
  final String Function(String boardId) boardLabel;
  final bool developerMode;
  final bool preferRecap;
  final bool streaming;
  final bool inSheet;
  final ValueChanged<String>? onInspectRunId;
  static String _hm(int ms) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
    return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    final edition = latestEdition;
    final catalog =
        edition != null && !streaming && edition.hasActivityBreakdown
        ? DailyWindowCatalog(edition)
        : null;
    return Container(
      key: const Key('daily_rail_panel'),
      width: inSheet ? double.infinity : 276,
      decoration: BoxDecoration(
        color: inSheet ? Colors.transparent : tokens.bgSurface,
        border: inSheet
            ? null
            : Border(left: BorderSide(color: tokens.borderSubtle)),
      ),
      child: ListView(
        shrinkWrap: inSheet,
        padding: inSheet
            ? const EdgeInsets.fromLTRB(16, 4, 16, 16)
            : const EdgeInsets.all(16),
        children: <Widget>[
          if (!inSheet) ...<Widget>[
            Row(
              children: <Widget>[
                Icon(
                  FLucideIcons.fileText,
                  size: 14,
                  color: tokens.inkSecondary,
                ),
                const SizedBox(width: 6),
                Text('本期依据', style: type.sectionHeading),
              ],
            ),
            Divider(height: 28, color: tokens.borderSubtle),
          ],
          if (streaming) ...[
            Text(
              '正在编排 · 尚未定稿',
              key: const Key('daily_live_provenance'),
              style: type.metaMono.copyWith(color: tokens.accentAi),
            ),
            const SizedBox(height: 12),
            if (latestEdition case final edition?) ...[
              _MetricRow(
                label: '覆盖窗口',
                value: '${_hm(edition.fromMs)}–${_hm(edition.toMs)}',
              ),
              _MetricRow(label: '窗口候选', value: '${edition.candidateCount} 帖'),
              if (edition.brief case final brief?) ...[
                if (brief.followUpdates.isNotEmpty)
                  _MetricRow(
                    label: '追更',
                    value: '${brief.followUpdates.length} 帖',
                  ),
                if (brief.leadStories.isNotEmpty)
                  _MetricRow(
                    label: '头条深读',
                    value: '${brief.leadStories.length} 条',
                  ),
                if (brief.scanCount > 0)
                  _MetricRow(label: '速览', value: '${brief.scanCount} 条'),
              ],
            ] else if (recap case final draft?) ...[
              _MetricRow(label: '阅读足迹', value: '${draft.totalReadCount} 帖'),
              _MetricRow(label: '深读', value: '${draft.deepReadCount} 帖'),
              if (draft.readUpdates.isNotEmpty)
                _MetricRow(
                  label: '读后续报',
                  value: '${draft.readUpdates.length} 帖',
                ),
              if (draft.missed.isNotEmpty)
                _MetricRow(label: '值得补看', value: '${draft.missed.length} 帖'),
            ],
          ] else if (preferRecap && recap != null) ...<Widget>[
            _MetricRow(label: '阅读足迹', value: '${recap!.totalReadCount} 帖'),
            _MetricRow(
              label: '足迹版块',
              value: recap!.footprintBoardIds.isEmpty
                  ? '—'
                  : recap!.footprintBoardIds.map(boardLabel).join('、'),
            ),
            _MetricRow(label: '读后续报', value: '${recap!.readUpdates.length} 帖'),
            _MetricRow(label: '安静足迹', value: '${recap!.quietReads.length} 帖'),
            _MetricRow(label: '错过推荐', value: '${recap!.missed.length} 帖'),
            _MetricRow(label: '核对过滤', value: '${recap!.droppedClaims} 处'),
            if (developerMode &&
                recap!.runId != null &&
                onInspectRunId != null) ...<Widget>[
              const SizedBox(height: 12),
              EditorialButton(
                label: '查看回顾 Trace',
                icon: FLucideIcons.terminal,
                variant: EditorialButtonVariant.subtle,
                compact: true,
                onPressed: () => onInspectRunId!(recap!.runId!),
              ),
            ],
          ] else if (latestEdition != null) ...<Widget>[
            _MetricRow(
              label: '覆盖窗口',
              value:
                  '${_hm(latestEdition!.fromMs)}–${_hm(latestEdition!.toMs)}',
            ),
            _MetricRow(
              label: '同步版块',
              value: latestEdition!.syncedBoardIds.isEmpty
                  ? '默认情报版块'
                  : latestEdition!.syncedBoardIds.map(boardLabel).join('、'),
            ),
            if (catalog == null)
              _MetricRow(
                label: '窗口候选',
                value: '${latestEdition!.candidateCount} 帖',
              ),
            if (catalog != null && edition != null) ...[
              _ActivitySpread(edition: edition, catalog: catalog),
              Divider(height: 28, color: tokens.borderSubtle),
              if (edition.hydratedCount != null)
                _MetricRow(
                  label: '预抓上限',
                  value:
                      '${edition.hydratedCount} / $kBriefMaxHydratedThreads 帖',
                ),
            ],
            if (latestEdition!.brief != null) ...<Widget>[
              if (latestEdition!.brief!.followUpdates.isNotEmpty ||
                  latestEdition!.brief!.quietFollowRefs.isNotEmpty)
                _MetricRow(
                  label: '你在追的',
                  value:
                      '${latestEdition!.brief!.followUpdates.length} 帖更新${latestEdition!.brief!.quietFollowRefs.isNotEmpty ? ' · ${latestEdition!.brief!.quietFollowRefs.length} 帖静默' : ''}',
                ),
              _MetricRow(
                label: '头条 / 速览',
                value:
                    '${latestEdition!.brief!.leadStories.length} 条头条 · ${latestEdition!.brief!.scanCount} 条速览',
              ),
              if (latestEdition!.brief!.serendipity.isNotEmpty)
                _MetricRow(
                  label: '破茧一隅',
                  value: '${latestEdition!.brief!.serendipity.length} 条',
                ),
              if (latestEdition!.brief!.droppedClaims > 0)
                _MetricRow(
                  label: '核对过滤',
                  value: '${latestEdition!.brief!.droppedClaims} 处',
                ),
            ] else if (!latestEdition!.isQuiet) ...<Widget>[
              _MetricRow(
                label: 'AI 精读',
                value: '${latestEdition!.cards.length} 帖',
              ),
              _MetricRow(label: '缓存命中', value: '${latestEdition!.cacheHits} 张'),
            ],
            _MetricRow(
              label: 'Token 用量',
              value:
                  '${latestEdition!.promptTokens} → ${latestEdition!.completionTokens}',
            ),
            _MetricRow(
              label: '编排模式',
              value: latestEdition!.brief != null
                  ? (latestEdition!.brief!.isDelta ? '增量续刊简报' : '总编通览简报')
                  : latestEdition!.isQuiet
                  ? '静默期'
                  : (latestEdition!.triageFellBack ? '本地规则降级' : '逐帖追平卡'),
              highlight: latestEdition!.triageFellBack,
            ),
            if (!inSheet &&
                catalog != null &&
                catalog.fresh.isNotEmpty &&
                (edition?.brief != null || edition?.isQuiet == true)) ...[
              Divider(height: 20, color: tokens.borderSubtle),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '本窗新发速览 (${catalog.fresh.length})',
                    style: type.sectionHeading.copyWith(
                      fontSize: 14,
                      color: tokens.inkPrimary,
                    ),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                    onTap: onShowFresh,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        '展开全貌 →',
                        style: type.uiLabel.copyWith(
                          fontSize: 12,
                          color: tokens.accentPrimary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              for (final row in catalog.fresh.take(6))
                InkWell(
                  key: Key('rail_fresh_${row.threadId}'),
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                  onTap: () => onOpenFresh?.call(row),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: DailyReadSlot(
                            DailyReads.caught(context, row.threadId),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Tooltip(
                                message: row.title,
                                child: Text(
                                  row.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: type.uiLabel.copyWith(
                                    fontSize: 13,
                                    color:
                                        DailyReads.caught(context, row.threadId)
                                        ? tokens.inkMuted
                                        : tokens.inkPrimary,
                                  ),
                                ),
                              ),
                              if (row.lastPostAtMs > 0 ||
                                  row.authorName?.isNotEmpty == true)
                                Text(
                                  [
                                    if (row.lastPostAtMs > 0)
                                      row.totalReplies == 0
                                          ? dailyHourMinute(row.lastPostAtMs)
                                          : '最后活跃 ${dailyHourMinute(row.lastPostAtMs)}',
                                    if (row.authorName?.isNotEmpty == true)
                                      row.authorName!,
                                  ].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: type.metaMono.copyWith(
                                    fontSize: 10.5,
                                    color: tokens.inkMuted,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (row.totalReplies != null)
                          Text(
                            '  ${row.totalReplies}回',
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
            if (developerMode &&
                latestEdition!.runId != null &&
                onInspectRunId != null) ...<Widget>[
              const SizedBox(height: 12),
              EditorialButton(
                label: '查看 Run 追踪',
                icon: FLucideIcons.terminal,
                variant: EditorialButtonVariant.ghost,
                compact: true,
                onPressed: () => onInspectRunId!(latestEdition!.runId!),
              ),
            ],
          ] else if (recap != null) ...<Widget>[
            _MetricRow(label: '阅读足迹', value: '${recap!.totalReadCount} 帖'),
            _MetricRow(
              label: '足迹版块',
              value: recap!.footprintBoardIds.isEmpty
                  ? '—'
                  : recap!.footprintBoardIds.map(boardLabel).join('、'),
            ),
            _MetricRow(label: '读后续报', value: '${recap!.readUpdates.length} 帖'),
            _MetricRow(label: '安静足迹', value: '${recap!.quietReads.length} 帖'),
            _MetricRow(label: '错过推荐', value: '${recap!.missed.length} 帖'),
            _MetricRow(label: '核对过滤', value: '${recap!.droppedClaims} 处'),
            if (developerMode &&
                recap!.runId != null &&
                onInspectRunId != null) ...<Widget>[
              const SizedBox(height: 12),
              EditorialButton(
                label: '查看回顾 Trace',
                icon: FLucideIcons.terminal,
                variant: EditorialButtonVariant.subtle,
                compact: true,
                onPressed: () => onInspectRunId!(recap!.runId!),
              ),
            ],
          ] else ...<Widget>[
            Text(
              '点击「追平」或「生成回顾」后，这里会列出窗口范围、同步版块、候选数、缓存命中与 Token 用量。',
              style: type.uiLabel.copyWith(
                fontSize: 12,
                height: 1.55,
                color: tokens.inkMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MetricRow extends StatelessWidget {
  const _MetricRow({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: type.metaMono.copyWith(
                fontSize: 11,
                color: tokens.inkMuted,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: type.metaMono.copyWith(
                fontWeight: FontWeight.w500,
                color: highlight ? tokens.semanticWarning : tokens.inkPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActivitySpread extends StatelessWidget {
  const _ActivitySpread({required this.edition, required this.catalog});
  final CatchupEdition edition;
  final DailyWindowCatalog catalog;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final following = catalog.replies.where((r) => r.following).length;
    Widget column(bool fresh) {
      final count = fresh ? edition.newThreadCount : edition.repliedThreadCount;
      final chosen = (fresh ? catalog.fresh : catalog.replies)
          .where((r) => catalog.featured.containsKey(r.threadId))
          .length;
      final color = fresh ? tokens.accentPrimary : tokens.inkPrimary;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            fresh ? '新发表' : '新回复',
            style: type.uiLabel.copyWith(
              color: tokens.inkSecondary,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 4),
          Text.rich(
            TextSpan(
              text: '$count',
              children: [
                TextSpan(
                  text: fresh ? ' 篇' : ' 帖',
                  style: type.metaMono.copyWith(color: color),
                ),
              ],
            ),
            style: type.metaMono.copyWith(
              color: color,
              fontSize: 23,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                '入选 $chosen',
                style: type.metaMono.copyWith(color: tokens.accentAi),
              ),
              if (!fresh) Text('追更 $following', style: type.metaMono),
            ],
          ),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: column(true)),
            VerticalDivider(width: 32, color: tokens.borderSubtle),
            Expanded(child: column(false)),
          ],
        ),
      ),
    );
  }
}
