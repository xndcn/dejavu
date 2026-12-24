import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:forui/forui.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/semantic/diagnostics.dart';
import '../settings/semantic_status.dart';
import 'debug_widgets.dart';

String debugMs(double ms) => ms >= 10000
    ? '${(ms / 1000).toStringAsFixed(1)} s'
    : '${ms.toStringAsFixed(ms < 10 ? 1 : 0)} ms';

extension SemanticKindLabel on SemanticKind {
  String get label => switch (this) {
    SemanticKind.post => '帖子正文',
    SemanticKind.note => '划线、笔记与批注',
    SemanticKind.favorite => '收藏标题',
    SemanticKind.ai => 'AI 摘要与日报',
    SemanticKind.image => '图片识字',
  };
}

/// Where the time of recent searches went.
class DebugSemanticSearchLog extends StatelessWidget {
  const DebugSemanticSearchLog(this.reports, {super.key});
  final List<SemanticSearchReport> reports;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    return DebugSectionCard(
      kicker: 'RECENT SEARCHES · ${reports.length}',
      title: '最近检索',
      icon: FLucideIcons.timer,
      tone: DebugTone.ai,
      children: [
        DebugLatencyWaterfallChart(
          samples: [
            for (final report in reports)
              DebugLatencyBarSample(
                primaryMs: report.matchMs.round(),
                secondaryMs: report.cardsMs.round(),
                isError: report.error != null,
              ),
          ],
          primaryColor: tokens.accentAi,
          secondaryColor: tokens.accentPrimary,
          primaryLabel: '向量检索',
          secondaryLabel: '取卡',
          compact: true,
        ),
        for (final report in reports.take(12))
          DebugDisclosure(
            key: ValueKey(report.time.microsecondsSinceEpoch),
            accentTone: report.error == null ? DebugTone.ai : DebugTone.danger,
            title: _RowTitle(
              report.error == null
                  ? '${debugMs(report.wallMs)} · ${report.cards} 条'
                        '${report.cold ? ' · 冷启动' : ''}'
                  : '检索失败',
            ),
            subtitle: _RowSubtitle(
              '${formatDebugClockMs(report.time)} · '
              '查询 ${report.queryLength} 字 · 候选 ${report.matches}'
              '${report.rounds > 1 ? ' · 扩大 ${report.rounds - 1} 次' : ''}',
              failed: report.error != null,
            ),
            details: () => [
              if (report.error case final error?)
                DebugNoticeStrip(message: error, tone: DebugTone.danger),
              DebugKvLedger(
                entries: [
                  ..._costEntries(report.cost),
                  (
                    label: '等待 worker',
                    value: debugMs(report.waitMs),
                    tone: null,
                  ),
                  (label: '读主库并取卡', value: debugMs(report.cardsMs), tone: null),
                ],
              ),
            ],
          ),
      ],
    );
  }
}

/// What recent passes over the library did, and why.
class DebugSemanticPassLog extends StatelessWidget {
  const DebugSemanticPassLog(this.reports, {super.key});
  final List<SemanticPassReport> reports;

  static DebugTone _tone(SemanticPassOutcome outcome) => switch (outcome) {
    SemanticPassOutcome.complete => DebugTone.trade,
    SemanticPassOutcome.stopped => DebugTone.neutral,
    SemanticPassOutcome.waiting => DebugTone.warn,
    SemanticPassOutcome.failed => DebugTone.danger,
  };

  @override
  Widget build(BuildContext context) => DebugSectionCard(
    kicker: 'RECENT PASSES · ${reports.length}',
    title: '最近整理',
    icon: FLucideIcons.listRestart,
    tone: DebugTone.editorial,
    children: [
      for (final report in reports.take(12))
        DebugDisclosure(
          key: ValueKey(report.time.microsecondsSinceEpoch),
          accentTone: _tone(report.outcome),
          title: _RowTitle(
            '${report.outcome.label} · '
            '更新 ${formatCount(report.done)} / ${formatCount(report.staleTotal)}'
            '${report.removed > 0 ? ' · 清除 ${formatCount(report.removed)}' : ''}',
          ),
          subtitle: _RowSubtitle(
            '${formatDebugClockMs(report.time)} · '
            '${debugMs(report.wallMs)} · 清点 ${formatCount(report.listed)} 条',
            failed: report.failed,
          ),
          details: () => [
            if (report.error case final error?)
              DebugNoticeStrip(message: error, tone: DebugTone.danger),
            DebugKvLedger(
              entries: [
                for (final MapEntry(:key, value: (:added, :changed))
                    in report.stale.entries)
                  (
                    label: '待更新 · ${key.label}',
                    value:
                        '新增 ${formatCount(added)} · '
                        '有变化 ${formatCount(changed)}',
                    tone: null,
                  ),
                (label: '清点与比对', value: debugMs(report.listMs), tone: null),
                (label: '读主库正文', value: debugMs(report.readMs), tone: null),
                ..._costEntries(report.cost),
                (label: '让出时间', value: debugMs(report.restMs), tone: null),
                if (report.cost.embedMs > 0)
                  (
                    label: '推理吞吐',
                    value:
                        '${(report.cost.passages * 1000 / report.cost.embedMs).toStringAsFixed(1)} 段/s · '
                        '${formatCount((report.cost.tokens * 1000 / report.cost.embedMs).round())} token/s',
                    tone: null,
                  ),
                (
                  label: '占满窗口的段落',
                  value: formatCount(report.cost.truncated),
                  tone: null,
                ),
              ],
            ),
          ],
        ),
    ],
  );
}

List<({String label, String value, DebugTone? tone})> _costEntries(
  SemanticCost cost,
) => [
  if (cost.modelLoadMs > 0)
    (label: '载入模型', value: debugMs(cost.modelLoadMs), tone: null),
  if (cost.indexLoadMs > 0)
    (label: '读入向量', value: debugMs(cost.indexLoadMs), tone: null),
  (
    label: '推理',
    value: '${debugMs(cost.embedMs)} · ${formatCount(cost.passages)} 段',
    tone: null,
  ),
  if (cost.scanMs > 0) (label: '扫描向量', value: debugMs(cost.scanMs), tone: null),
  if (cost.writeMs > 0)
    (label: '写入索引', value: debugMs(cost.writeMs), tone: null),
];

class _RowTitle extends StatelessWidget {
  const _RowTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: DejavuTypography.of(context).uiLabel.copyWith(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: DejavuThemeTokens.of(context).inkPrimary,
    ),
  );
}

class _RowSubtitle extends StatelessWidget {
  const _RowSubtitle(this.text, {this.failed = false});
  final String text;
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    return Text(
      text,
      style: DejavuTypography.of(context).metaMono.copyWith(
        fontSize: 10.5,
        color: failed ? tokens.semanticDanger : tokens.inkMuted,
      ),
    );
  }
}
