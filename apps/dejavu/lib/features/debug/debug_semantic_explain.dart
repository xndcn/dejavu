import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/semantic/explain.dart';
import '../../core/semantic_service.dart';
import '../search/similar_search.dart' show similarResultLimit;
import '../settings/semantic_status.dart';
import 'debug_semantic_log.dart';
import 'debug_widgets.dart';

/// Takes one search apart: tokens, scores, and what happened to each match.
/// The text stays on this page and is never logged or exported.
class DebugSemanticExplainCard extends ConsumerStatefulWidget {
  const DebugSemanticExplainCard({required this.service, super.key});
  final SemanticService service;

  @override
  ConsumerState<DebugSemanticExplainCard> createState() => _ExplainState();
}

class _ExplainState extends ConsumerState<DebugSemanticExplainCard> {
  final _query = TextEditingController();
  final _postId = TextEditingController();
  bool _busy = false;
  String? _error;
  SemanticExplanation? _result;

  @override
  void dispose() {
    _query.dispose();
    _postId.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    if (_busy || _query.text.trim().isEmpty || !widget.service.enabled) return;
    // The result is below the fields, where the keyboard would cover it. On
    // the desktop the field keeps the focus for the next try.
    if (defaultTargetPlatform == TargetPlatform.android) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final id = _postId.text.trim();
      final result = await widget.service.explain(
        _query.text,
        postId: id.isEmpty ? null : id,
        limit: similarResultLimit,
        boardIds: boardIdsUnder(
          ref.read(boardCatalogProvider),
          ref.read(visibleRootBoardIdsProvider),
        ),
      );
      if (mounted) setState(() => _result = result);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => DebugSectionCard(
    kicker: 'SEARCH ANATOMY · LOCAL ONLY',
    title: '检索解剖',
    icon: FLucideIcons.scanSearch,
    tone: DebugTone.ai,
    children: [
      DebugInputField(
        key: const Key('semantic_explain_query'),
        label: '查询',
        hint: '用自己的话描述要找的内容',
        controller: _query,
        icon: FLucideIcons.search,
        ai: true,
        onSubmitted: (_) => _run(),
      ),
      const SizedBox(height: 8),
      DebugInputField(
        key: const Key('semantic_explain_post'),
        label: '期望楼层 ID（可选）',
        hint: '查这一楼排第几，或为什么搜不到',
        controller: _postId,
        mono: true,
        onSubmitted: (_) => _run(),
      ),
      const SizedBox(height: 10),
      group([
        EditorialButton(
          key: const Key('semantic_explain_run'),
          label: _busy ? '分析中…' : '分析这次检索',
          icon: FLucideIcons.play,
          compact: true,
          variant: EditorialButtonVariant.ai,
          onPressed: _busy || !widget.service.enabled ? null : _run,
        ),
      ]),
      if (_error case final error?) ...[
        const SizedBox(height: 10),
        DebugNoticeStrip(message: error, tone: DebugTone.danger),
      ],
      if (_result case final result?) ...[
        const SizedBox(height: 12),
        _Explanation(result),
      ],
    ],
  );
}

class _Explanation extends StatelessWidget {
  const _Explanation(this.result);
  final SemanticExplanation result;

  @override
  Widget build(BuildContext context) {
    final (:tokens, :cost, :scores, :verdicts, :wanted) = result;
    double at(int rank) => scores[rank.clamp(0, scores.length - 1)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DebugMetricGrid(
          minTileWidth: 108,
          children: [
            DebugMetricTile(
              label: '查询 token',
              value: '${tokens.pieces.length}',
              subtitle: '未登录词 ${tokens.unknown}',
              tone: tokens.unknown > 0 || tokens.full
                  ? DebugTone.warn
                  : DebugTone.neutral,
            ),
            DebugMetricTile(
              label: '推理 / 扫描',
              value:
                  '${cost.embedMs.toStringAsFixed(1)} / ${cost.scanMs.toStringAsFixed(1)} ms',
              subtitle: cost.passages == 0 ? '沿用上次的查询向量' : null,
            ),
            if (scores.isNotEmpty) ...[
              DebugMetricTile(
                label: '最高 / 第 10 分',
                value:
                    '${at(0).toStringAsFixed(3)} / ${at(9).toStringAsFixed(3)}',
                subtitle: '差 ${(at(0) - at(9)).toStringAsFixed(3)}',
                tone: DebugTone.ai,
              ),
              DebugMetricTile(
                label: '全库中位分',
                value: at(scores.length ~/ 2).toStringAsFixed(3),
                subtitle: '共 ${formatCount(scores.length)} 条',
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        DebugKvLedger(
          entries: [(label: '分词', value: tokens.pieces.join(' '), tone: null)],
        ),
        if (tokens.full)
          const DebugNoticeStrip(
            message: '查询占满 256 个 token，结尾可能被截断。',
            tone: DebugTone.warn,
          ),
        if (wanted != null) ...[
          const SizedBox(height: 8),
          _WantedNotice(wanted),
        ],
        if (verdicts.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            _tally(verdicts),
            style: DejavuTypography.of(context).metaMono.copyWith(
              fontSize: 11,
              color: DejavuThemeTokens.of(context).inkSecondary,
            ),
          ),
          const SizedBox(height: 4),
        ],
        for (final (i, verdict) in verdicts.take(_rows).indexed)
          _VerdictRow(rank: i + 1, verdict: verdict),
        if (verdicts.isEmpty)
          const DebugNoticeStrip(
            message: '索引里还没有可比较的内容。',
            tone: DebugTone.neutral,
          ),
      ],
    );
  }
}

const _rows = 60;

/// How far down the ranking the list had to go, and why.
String _tally(List<SemanticVerdict> verdicts) {
  final counts = <SemanticFate, int>{};
  for (final verdict in verdicts) {
    counts.update(verdict.fate, (n) => n + 1, ifAbsent: () => 1);
  }
  return [
    '看到第 ${formatCount(verdicts.length)} 名为止',
    for (final MapEntry(:key, :value) in counts.entries)
      '${key.short} $value 条',
    if (verdicts.length > _rows) '以下只列前 $_rows 名',
  ].join(' · ');
}

extension on SemanticFate {
  String get short => switch (this) {
    SemanticFate.shown => '展示',
    SemanticFate.repeated => '重复',
    SemanticFate.threadFull => '同帖折叠',
    SemanticFate.unavailable => '已删除或隐藏',
  };

  String get label => switch (this) {
    SemanticFate.shown => '展示',
    SemanticFate.repeated => '与前面重复',
    SemanticFate.threadFull => '同帖已满 $semanticHitsPerThread 条',
    SemanticFate.unavailable => '已删除或版块隐藏',
  };

  DebugTone get tone => switch (this) {
    SemanticFate.shown => DebugTone.trade,
    SemanticFate.repeated || SemanticFate.threadFull => DebugTone.neutral,
    SemanticFate.unavailable => DebugTone.warn,
  };
}

class _WantedNotice extends StatelessWidget {
  const _WantedNotice(this.wanted);
  final SemanticPlacement wanted;

  @override
  Widget build(BuildContext context) => DebugNoticeStrip(
    message: switch (wanted) {
      (:final postId, :final rank?, :final verdict?, presence: _) =>
        '楼层 $postId 排第 $rank，得分 '
            '${verdict.match.score.toStringAsFixed(3)} · ${verdict.fate.label}',
      (:final postId, :final rank?, verdict: null, :final presence) =>
        '楼层 $postId 排第 ${formatCount(rank)} · ${presence.label}',
      _ => '楼层 ${wanted.postId}：${wanted.presence.label}',
    },
    tone: wanted.verdict?.fate == SemanticFate.shown
        ? DebugTone.trade
        : DebugTone.warn,
  );
}

class _VerdictRow extends StatelessWidget {
  const _VerdictRow({required this.rank, required this.verdict});
  final int rank;
  final SemanticVerdict verdict;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final (:match, :card, :fate) = verdict;
    final muted = fate != SemanticFate.shown;
    return DebugDisclosure(
      key: ValueKey('semantic_verdict_${match.key.kind.name}_${match.key.ref}'),
      accentTone: fate.tone,
      title: Text(
        '$rank · ${card?.hit.title ?? match.key.ref}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: type.uiLabel.copyWith(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: muted ? tokens.inkMuted : tokens.inkPrimary,
        ),
      ),
      subtitle: Text(
        '${match.score.toStringAsFixed(3)} · ${match.key.kind.label} · '
        '${fate.label}',
        style: type.metaMono.copyWith(fontSize: 10.5, color: tokens.inkMuted),
      ),
      details: () => [
        DebugKvLedger(
          entries: [
            (label: '内容标识', value: match.key.ref, tone: null),
            (label: '命中的向量', value: '第 ${match.passage + 1} 个', tone: null),
            if (card != null) (label: '命中的段落', value: card.passage, tone: null),
          ],
        ),
      ],
    );
  }
}
