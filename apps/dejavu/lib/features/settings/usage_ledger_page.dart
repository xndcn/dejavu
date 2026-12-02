import 'dart:async';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/providers.dart';

/// Editorial Token Usage Ledger panel showing daily/monthly budget bars,
/// per-feature breakdown (`threadSummary`, `hotRadar`, `dailyDigest`),
/// optional cost estimation, and one-tap RFC 4180 CSV export.
class UsageLedgerCard extends ConsumerStatefulWidget {
  const UsageLedgerCard({super.key, this.exportDirectoryOverride});

  final Directory? exportDirectoryOverride;

  @override
  ConsumerState<UsageLedgerCard> createState() => _UsageLedgerCardState();
}

class _UsageLedgerCardState extends ConsumerState<UsageLedgerCard> {
  UsageTotals _today = UsageTotals.zero;
  UsageTotals _month = UsageTotals.zero;
  Map<AiFeature, UsageTotals> _byFeature = const <AiFeature, UsageTotals>{};
  bool _loading = true;
  bool _exporting = false;
  String? _exportedPath;
  String? _exportError;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    final ledger = ref.read(usageLedgerProvider);
    final nowLocal = DateTime.now();
    final dayStart = DateTime(
      nowLocal.year,
      nowLocal.month,
      nowLocal.day,
    ).toUtc();
    final monthStart = DateTime(nowLocal.year, nowLocal.month, 1).toUtc();
    final nowUtc = DateTime.now().toUtc().add(const Duration(seconds: 1));

    final today = await ledger.sumRange(dayStart, nowUtc);
    final month = await ledger.sumRange(monthStart, nowUtc);
    final features = await ledger.sumByFeature(monthStart, nowUtc);
    if (!mounted) return;
    setState(() {
      _today = today;
      _month = month;
      _byFeature = features;
      _loading = false;
    });
  }

  Future<void> _exportCsv() async {
    setState(() {
      _exporting = true;
      _exportedPath = null;
      _exportError = null;
    });
    try {
      final ledger = ref.read(usageLedgerProvider);
      final records = await ledger.exportRecords();
      final csv = encodeUsageCsv(records);
      final dir =
          widget.exportDirectoryOverride ??
          await getApplicationDocumentsDirectory();
      await dir.create(recursive: true);
      final now = DateTime.now();
      final stamp =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
      final file = File(p.join(dir.path, 'dejavu-ai-usage-$stamp.csv'));
      await file.writeAsString(csv, flush: true);
      unawaited(HapticFeedback.lightImpact());
      if (!mounted) return;
      setState(() {
        _exporting = false;
        _exportedPath = file.path;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _exporting = false;
        _exportError = '导出 CSV 失败：$error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final settings = ref.watch(appSettingsProvider);
    final budget = settings.toBudgetConfig();

    final monthCost = budget.estimateCost(
      LlmUsage(
        promptTokens: _month.promptTokens,
        completionTokens: _month.completionTokens,
      ),
    );

    return DejavuSurface(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    FLucideIcons.barChart3,
                    size: 16,
                    color: tokens.accentAi,
                  ),
                  const SizedBox(width: 8),
                  Text('TOKEN 用量账本', style: type.microCaps),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  IconButton(
                    tooltip: '刷新账本',
                    onPressed: _refresh,
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      FLucideIcons.refreshCw,
                      size: 14,
                      color: tokens.inkSecondary,
                    ),
                  ),
                  EditorialButton(
                    key: const Key('export_usage_csv'),
                    label: _exporting ? '导出中…' : '导出 CSV',
                    icon: FLucideIcons.download,
                    compact: true,
                    variant: EditorialButtonVariant.subtle,
                    onPressed: _exporting ? null : _exportCsv,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (_loading)
            const EditorialPulseSkeleton(height: 64)
          else ...<Widget>[
            _BudgetMeterRow(
              label: '今日用量',
              used: _today.totalTokens,
              limit: settings.dailyTokenLimit,
            ),
            const SizedBox(height: 12),
            _BudgetMeterRow(
              label: '本月用量',
              used: _month.totalTokens,
              limit: settings.monthlyTokenLimit,
              trailingExtra: monthCost == null
                  ? null
                  : '≈ \$${monthCost.toStringAsFixed(4)}',
            ),
            const SizedBox(height: 16),
            Divider(height: 1, color: tokens.borderSubtle),
            const SizedBox(height: 12),
            Text('本月功能分布', style: type.microCaps),
            const SizedBox(height: 8),
            for (final feature in AiFeature.values) ...<Widget>[
              _FeatureUsageRow(
                feature: feature,
                totals: _byFeature[feature] ?? UsageTotals.zero,
              ),
              const SizedBox(height: 6),
            ],
          ],
          if (_exportedPath != null) ...<Widget>[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: tokens.semanticPositive.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              ),
              child: Text(
                '已导出 RFC 4180 CSV：$_exportedPath',
                style: type.metaMono.copyWith(color: tokens.semanticPositive),
              ),
            ),
          ],
          if (_exportError != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              _exportError!,
              style: type.metaMono.copyWith(color: tokens.semanticDanger),
            ),
          ],
        ],
      ),
    );
  }
}

class _BudgetMeterRow extends StatelessWidget {
  const _BudgetMeterRow({
    required this.label,
    required this.used,
    required this.limit,
    this.trailingExtra,
  });

  final String label;
  final int used;
  final int limit;
  final String? trailingExtra;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final ratio = limit <= 0 ? 0.0 : (used / limit).clamp(0.0, 1.0);
    final barColor = ratio >= 1.0
        ? tokens.semanticDanger
        : ratio >= 0.8
        ? tokens.semanticWarning
        : tokens.accentAi;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 4,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Text(label, style: type.uiLabel.copyWith(fontSize: 13)),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: <Widget>[
                Text(
                  limit > 0 ? '$used / $limit tok' : '$used tok（无上限）',
                  style: type.metaMono.copyWith(
                    color: ratio >= 0.8 ? barColor : tokens.inkSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (trailingExtra != null)
                  Text(
                    trailingExtra!,
                    style: type.metaMono.copyWith(
                      color: tokens.semanticPositive,
                    ),
                  ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
          child: Container(
            height: 6,
            color: tokens.bgSubtle,
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: ratio,
              child: ColoredBox(color: barColor),
            ),
          ),
        ),
      ],
    );
  }
}

class _FeatureUsageRow extends StatelessWidget {
  const _FeatureUsageRow({required this.feature, required this.totals});

  final AiFeature feature;
  final UsageTotals totals;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final label = switch (feature) {
      AiFeature.debugProbe => '调试探针',
      AiFeature.threadSummary => '单帖脉络总结',
      AiFeature.threadQa => '追问本帖问答',
      AiFeature.dailyRecap => '昨日回顾',
      AiFeature.watchlistRadar => '关注雷达',
      AiFeature.topicBroadsheet => '社区专题',
      AiFeature.hotRadar => '热帖雷达聚类',
      AiFeature.dailyDigest => '每日社区简报',
    };
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            label,
            style: type.uiLabel.copyWith(
              fontSize: 12.5,
              color: tokens.inkSecondary,
            ),
          ),
        ),
        Text(
          '${totals.requestCount} 次 · ${totals.totalTokens} tok',
          style: type.metaMono,
        ),
      ],
    );
  }
}
