import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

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
    super.key,
  });

  final CatchupEdition? latestEdition;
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
                Text(
                  '本期依据',
                  style: type.sectionHeading.copyWith(fontSize: 13.5),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Divider(height: 1, color: tokens.borderSubtle),
            const SizedBox(height: 12),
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
                if (brief.quickScan.isNotEmpty)
                  _MetricRow(label: '速览', value: '${brief.quickScan.length} 条'),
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
            _MetricRow(
              label: '窗口候选',
              value: '${latestEdition!.candidateCount} 帖',
            ),
            if (latestEdition!.brief != null) ...<Widget>[
              _MetricRow(
                label: '你在追的',
                value:
                    '${latestEdition!.brief!.followUpdates.length} 帖更新${latestEdition!.brief!.quietFollowRefs.isNotEmpty ? ' · ${latestEdition!.brief!.quietFollowRefs.length} 帖静默' : ''}',
              ),
              _MetricRow(
                label: '头条 / 速览',
                value:
                    '${latestEdition!.brief!.leadStories.length} 条头条 · ${latestEdition!.brief!.quickScan.length} 条速览',
              ),
              _MetricRow(
                label: '破茧一隅',
                value: '${latestEdition!.brief!.serendipity.length} 帖',
              ),
              _MetricRow(
                label: '核对过滤',
                value: '${latestEdition!.brief!.droppedClaims} 处',
              ),
            ] else ...<Widget>[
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
                  : (latestEdition!.triageFellBack ? '本地规则降级' : '逐帖追平卡'),
              highlight: latestEdition!.triageFellBack,
            ),
            if (developerMode &&
                latestEdition!.runId != null &&
                onInspectRunId != null) ...<Widget>[
              const SizedBox(height: 12),
              EditorialButton(
                label: '查看 Run 追踪',
                icon: FLucideIcons.terminal,
                variant: EditorialButtonVariant.subtle,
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
              style: type.metaMono.copyWith(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: highlight ? tokens.semanticWarning : tokens.inkPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
