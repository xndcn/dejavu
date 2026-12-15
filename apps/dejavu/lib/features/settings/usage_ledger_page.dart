import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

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
import '../../core/settings_state.dart';
import '../profile/profile_widgets.dart' show formatGroupedInt;

enum _BreakdownTab { feature, model }

String formatCompactTokens(int tokens) {
  if (tokens >= 1000000) {
    return '${(tokens / 1000000).toStringAsFixed(2)}M';
  }
  if (tokens >= 10000) {
    return '${(tokens / 1000).toStringAsFixed(1)}k';
  }
  return formatGroupedInt(tokens);
}

String _formatUsd(double amount) {
  if (amount == 0) return '\$0.00';
  if (amount < 0.01) return '\$${amount.toStringAsFixed(4)}';
  if (amount < 10) return '\$${amount.toStringAsFixed(3)}';
  return '\$${amount.toStringAsFixed(2)}';
}

String _featureLabel(AiFeature feature) => switch (feature) {
  AiFeature.imageReading => 'AI 读图',
  AiFeature.composerAssist => '书写坞 AI 助手',
  AiFeature.prePostDuplicateCheck => '发帖前搜论坛判重',
  AiFeature.selectionExplain => '划词原位解读',
  AiFeature.threadGist => '列表速览微摘要',
  AiFeature.debugProbe => '调试探针',
  AiFeature.threadSummary => '单帖脉络总结',
  AiFeature.threadQa => '追问本帖问答',
  AiFeature.dailyChronicle => '每日活版时间轴',
  AiFeature.livingDossier => '深度专题研究',
  AiFeature.forumGlobalQa => '全站随手问',
  AiFeature.memberProfile => '人物画像',
  AiFeature.dailyRecap => '历史个人回顾',
  AiFeature.watchlistRadar => '关注雷达（归档）',
  AiFeature.topicBroadsheet => '社区专题（归档）',
  AiFeature.hotRadar => '热帖雷达聚类',
  AiFeature.dailyDigest => '每日社区简报',
};

/// Upgraded AI Usage Analytics & Budget Ledger (Prototype 3 inverted pyramid):
/// - Header with range selector (今日 / 近 7 天 / 本月), refresh & RFC 4180 CSV export
/// - Conditional 80%/100% budget warning banner
/// - Tier 1: 3 KPI cards (Total Tokens + stacked bar, Est. Cost + Monthly Projection, Prompt Cache Efficiency)
/// - Tier 2: Dual budget guardrails with 80% tick + inline collapsible budget & pricing editor
/// - Tier 3: 14-day stacked trend chart (click/hover readout) + Feature/Model breakdown toggle card
class UsageLedgerCard extends ConsumerStatefulWidget {
  const UsageLedgerCard({
    super.key,
    this.exportDirectoryOverride,
    this.onBudgetChanged,
  });

  final Directory? exportDirectoryOverride;
  final VoidCallback? onBudgetChanged;

  @override
  ConsumerState<UsageLedgerCard> createState() => _UsageLedgerCardState();
}

class _UsageLedgerCardState extends ConsumerState<UsageLedgerCard> {
  static const UsageAnalyticsAggregator _aggregator =
      UsageAnalyticsAggregator();

  UsageTimeRange _range = UsageTimeRange.thisMonth;
  _BreakdownTab _breakdownTab = _BreakdownTab.feature;
  bool _showAllFeatures = false;
  bool _editingGuardrails = false;
  int? _selectedSeriesIndex;

  List<UsageRecord> _records = const <UsageRecord>[];
  bool _loading = true;
  bool _exporting = false;
  String? _exportedPath;
  String? _exportError;
  String? _budgetSavedNotice;

  late final TextEditingController _dailyLimitCtrl;
  late final TextEditingController _monthlyLimitCtrl;
  late final TextEditingController _inPriceCtrl;
  late final TextEditingController _outPriceCtrl;
  final GlobalKey _guardrailKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    final s = ref.read(appSettingsProvider);
    _dailyLimitCtrl = TextEditingController(text: '${s.dailyTokenLimit}');
    _monthlyLimitCtrl = TextEditingController(text: '${s.monthlyTokenLimit}');
    _inPriceCtrl = TextEditingController(
      text: s.inputPricePerMillion?.toString() ?? '',
    );
    _outPriceCtrl = TextEditingController(
      text: s.outputPricePerMillion?.toString() ?? '',
    );
    unawaited(_refresh());
  }

  @override
  void dispose() {
    _dailyLimitCtrl.dispose();
    _monthlyLimitCtrl.dispose();
    _inPriceCtrl.dispose();
    _outPriceCtrl.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    final ledger = ref.read(usageLedgerProvider);
    final nowLocal = DateTime.now();
    final today = DateTime(nowLocal.year, nowLocal.month, nowLocal.day);
    final monthStart = DateTime(today.year, today.month, 1);
    final seriesStart = DateTime(today.year, today.month, today.day - 13);
    final fetchStart = seriesStart.isBefore(monthStart)
        ? seriesStart
        : monthStart;
    final tomorrowStart = DateTime(today.year, today.month, today.day + 1);
    try {
      final records = await ledger.exportRecords(
        fromInclusive: fetchStart.toUtc(),
        toExclusive: tomorrowStart.toUtc(),
      );
      if (!mounted) return;
      setState(() {
        _records = records;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  void _openGuardrailEditor() {
    setState(() {
      _editingGuardrails = true;
      _budgetSavedNotice = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _guardrailKey.currentContext;
      if (ctx != null) {
        unawaited(
          Scrollable.ensureVisible(
            ctx,
            alignment: 0.25,
            duration: DejavuMotion.standard(context),
            curve: DejavuMotion.standardCurve,
          ),
        );
      }
    });
  }

  Future<void> _applyGuardrails({bool showNotice = true}) async {
    final current = ref.read(appSettingsProvider);
    final dailyRaw = _dailyLimitCtrl.text.trim();
    final monthlyRaw = _monthlyLimitCtrl.text.trim();
    final inRaw = _inPriceCtrl.text.trim();
    final outRaw = _outPriceCtrl.text.trim();

    final parsedDaily = dailyRaw.isEmpty ? 0 : int.tryParse(dailyRaw);
    final parsedMonthly = monthlyRaw.isEmpty ? 0 : int.tryParse(monthlyRaw);
    final parsedIn = inRaw.isEmpty ? null : double.tryParse(inRaw);
    final parsedOut = outRaw.isEmpty ? null : double.tryParse(outRaw);

    if (parsedDaily == null ||
        parsedMonthly == null ||
        (inRaw.isNotEmpty &&
            (parsedIn == null || !parsedIn.isFinite || parsedIn < 0)) ||
        (outRaw.isNotEmpty &&
            (parsedOut == null || !parsedOut.isFinite || parsedOut < 0))) {
      return;
    }

    await ref
        .read(appSettingsProvider.notifier)
        .updateBudgetAndPricing(
          dailyTokenLimit: parsedDaily < 0
              ? current.dailyTokenLimit
              : parsedDaily,
          monthlyTokenLimit: parsedMonthly < 0
              ? current.monthlyTokenLimit
              : parsedMonthly,
          inputPricePerMillion: parsedIn,
          outputPricePerMillion: parsedOut,
        );
    widget.onBudgetChanged?.call();
    if (!mounted) return;
    if (showNotice) {
      unawaited(HapticFeedback.lightImpact());
      setState(() => _budgetSavedNotice = '预算护栏与单价已实时生效');
    }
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

    final snapshot = _aggregator.aggregate(
      _records,
      range: _range,
      budget: budget,
    );

    final dayRatio = settings.dailyTokenLimit > 0
        ? snapshot.todayTokens / settings.dailyTokenLimit
        : 0.0;
    final monthRatio = settings.monthlyTokenLimit > 0
        ? snapshot.monthTokens / settings.monthlyTokenLimit
        : 0.0;
    final maxRatio = math.max(dayRatio, monthRatio);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Header bar: Title + Range segmented control + Refresh + Export CSV
        DejavuSurface(
          padding: const EdgeInsets.all(16),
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
                      Text(
                        'AI 用量与预算账本',
                        style: type.uiLabel.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 4,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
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
              const SizedBox(height: 12),
              EditorialSegmentedControl<UsageTimeRange>(
                key: const Key('usage_time_range_control'),
                compact: true,
                maxLabelLines: 2,
                segments: const <EditorialSegment<UsageTimeRange>>[
                  EditorialSegment(value: UsageTimeRange.today, label: '今日'),
                  EditorialSegment(
                    value: UsageTimeRange.last7Days,
                    label: '近 7 天',
                  ),
                  EditorialSegment(
                    value: UsageTimeRange.thisMonth,
                    label: '本月',
                  ),
                ],
                selected: _range,
                onChanged: (next) => setState(() => _range = next),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        if (_loading)
          const DejavuSurface(
            padding: EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                EditorialPulseSkeleton(height: 68),
                SizedBox(height: 12),
                EditorialPulseSkeleton(height: 96),
              ],
            ),
          )
        else ...<Widget>[
          // Conditional budget alert banner (>=80% warning, >=100% danger)
          if (maxRatio >= 0.8) ...<Widget>[
            _BudgetAlertBanner(
              exceeded: maxRatio >= 1.0,
              dayRatio: dayRatio,
              monthRatio: monthRatio,
              projectedMonthlyCost: snapshot.projectedMonthlyCost,
              onAdjust: _openGuardrailEditor,
            ),
            const SizedBox(height: 12),
          ],

          // Tier 1: 3 KPI cards (3 columns on wide, vertical stack on narrow)
          LayoutBuilder(
            builder: (context, constraints) {
              final wide =
                  constraints.maxWidth >= 560 &&
                  MediaQuery.textScalerOf(context).scale(14) <= 18;
              final cardTokens = _KpiTotalTokensCard(snapshot: snapshot);
              final cardCost = _KpiCostCard(
                snapshot: snapshot,
                settings: settings,
                onOpenPricing: _openGuardrailEditor,
              );
              final cardCache = _KpiCacheEfficiencyCard(snapshot: snapshot);

              if (wide) {
                return IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Expanded(child: cardTokens),
                      const SizedBox(width: 10),
                      Expanded(child: cardCost),
                      const SizedBox(width: 10),
                      Expanded(child: cardCache),
                    ],
                  ),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  cardTokens,
                  const SizedBox(height: 10),
                  cardCost,
                  const SizedBox(height: 10),
                  cardCache,
                ],
              );
            },
          ),
          const SizedBox(height: 12),

          // Tier 2: Budget guardrails + inline budget & pricing editor
          DejavuSurface(
            key: _guardrailKey,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text('预算水位护栏', style: type.microCaps),
                    EditorialButton(
                      key: const Key('usage_toggle_guardrails_editor'),
                      label: _editingGuardrails ? '收起护栏设置' : '调整预算与单价',
                      icon: FLucideIcons.slidersHorizontal,
                      compact: true,
                      variant: EditorialButtonVariant.subtle,
                      onPressed: () {
                        unawaited(HapticFeedback.selectionClick());
                        setState(() {
                          _editingGuardrails = !_editingGuardrails;
                          _budgetSavedNotice = null;
                        });
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _BudgetMeterRow(
                  label: '今日预算',
                  used: snapshot.todayTokens,
                  limit: settings.dailyTokenLimit,
                ),
                const SizedBox(height: 12),
                _BudgetMeterRow(
                  label: '本月预算',
                  used: snapshot.monthTokens,
                  limit: settings.monthlyTokenLimit,
                  trailingExtra: snapshot.estimatedCost == null
                      ? null
                      : '≈ ${_formatUsd(snapshot.estimatedCost!)}',
                ),
                if (_editingGuardrails) ...<Widget>[
                  const SizedBox(height: 14),
                  Divider(height: 1, color: tokens.borderSubtle),
                  const SizedBox(height: 14),
                  _GuardrailEditorForm(
                    dailyCtrl: _dailyLimitCtrl,
                    monthlyCtrl: _monthlyLimitCtrl,
                    inPriceCtrl: _inPriceCtrl,
                    outPriceCtrl: _outPriceCtrl,
                    onChangedLive: () =>
                        unawaited(_applyGuardrails(showNotice: false)),
                    onApply: () =>
                        unawaited(_applyGuardrails(showNotice: true)),
                    savedNotice: _budgetSavedNotice,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Tier 3: 14-day stacked trend chart + Feature/Model breakdown card
          LayoutBuilder(
            builder: (context, constraints) {
              final wide =
                  constraints.maxWidth >= 600 &&
                  MediaQuery.textScalerOf(context).scale(14) <= 18;
              final trendCard = _DailyStackedTrendCard(
                series: snapshot.dailySeries,
                selectedIndex: _selectedSeriesIndex,
                onSelectIndex: (idx) =>
                    setState(() => _selectedSeriesIndex = idx),
              );
              final breakdownCard = _UsageBreakdownCard(
                snapshot: snapshot,
                activeTab: _breakdownTab,
                showAllFeatures: _showAllFeatures,
                onSelectTab: (tab) => setState(() => _breakdownTab = tab),
                onToggleShowAll: () =>
                    setState(() => _showAllFeatures = !_showAllFeatures),
              );
              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(flex: 11, child: trendCard),
                    const SizedBox(width: 12),
                    Expanded(flex: 10, child: breakdownCard),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  trendCard,
                  const SizedBox(height: 12),
                  breakdownCard,
                ],
              );
            },
          ),
        ],

        if (_exportedPath != null) ...<Widget>[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: tokens.semanticPositiveSoft,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(color: tokens.semanticPositiveBorder),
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
    );
  }
}

class _BudgetAlertBanner extends StatelessWidget {
  const _BudgetAlertBanner({
    required this.exceeded,
    required this.dayRatio,
    required this.monthRatio,
    required this.projectedMonthlyCost,
    required this.onAdjust,
  });

  final bool exceeded;
  final double dayRatio;
  final double monthRatio;
  final double? projectedMonthlyCost;
  final VoidCallback onAdjust;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final accent = exceeded ? tokens.semanticDanger : tokens.semanticWarning;
    final bg = exceeded
        ? tokens.semanticDangerSoft
        : tokens.semanticWarningSoft;
    final border = exceeded
        ? tokens.semanticDangerBorder
        : tokens.semanticWarningBorder;

    final pct = (math.max(dayRatio, monthRatio) * 100).round();
    final scope = dayRatio >= monthRatio ? '今日' : '本月';
    final detail = exceeded
        ? '$scope Token 预算已达 $pct%（已触及上限，新请求将被护栏拦截）'
        : '$scope Token 预算已使用 $pct%${projectedMonthlyCost != null ? ' · 按当前速率月末约 ${_formatUsd(projectedMonthlyCost!)}' : ''}';

    return Container(
      key: const Key('usage_budget_alert_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
        border: Border.all(color: border),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                exceeded
                    ? FLucideIcons.shieldAlert
                    : FLucideIcons.alertTriangle,
                size: 15,
                color: accent,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  detail,
                  style: type.metaMono.copyWith(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: accent,
                  ),
                ),
              ),
            ],
          ),
          EditorialButton(
            label: '调整护栏',
            compact: true,
            variant: EditorialButtonVariant.subtle,
            onPressed: onAdjust,
          ),
        ],
      ),
    );
  }
}

class _KpiTotalTokensCard extends StatelessWidget {
  const _KpiTotalTokensCard({required this.snapshot});

  final UsageAnalyticsSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final total = snapshot.totalTokens;
    final uncachedFlex = snapshot.uncachedPromptTokens;
    final cachedFlex = snapshot.cachedTokens;
    final completionFlex = snapshot.completionTokens;

    return DejavuSurface(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 6,
            runSpacing: 2,
            alignment: WrapAlignment.spaceBetween,
            children: <Widget>[
              Text('总消耗 TOKENS', style: type.microCaps),
              Text(
                '${snapshot.requestCount} 次请求',
                style: type.metaMono.copyWith(
                  fontSize: 10.5,
                  color: tokens.inkMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            formatCompactTokens(total),
            key: const Key('usage_kpi_total_tokens'),
            style: type.metaMono.copyWith(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: tokens.accentAi,
            ),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
            child: SizedBox(
              height: 5,
              child: total <= 0
                  ? ColoredBox(color: tokens.bgSubtle)
                  : Row(
                      children: <Widget>[
                        if (uncachedFlex > 0)
                          Expanded(
                            flex: uncachedFlex,
                            child: ColoredBox(color: tokens.accentAi),
                          ),
                        if (cachedFlex > 0)
                          Expanded(
                            flex: cachedFlex,
                            child: ColoredBox(color: tokens.semanticPositive),
                          ),
                        if (completionFlex > 0)
                          Expanded(
                            flex: completionFlex,
                            child: ColoredBox(color: tokens.accentPrimary),
                          ),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '输入 ${formatCompactTokens(snapshot.promptTokens)} · 输出 ${formatCompactTokens(snapshot.completionTokens)} · 均 ${formatCompactTokens(snapshot.avgTokensPerRequest.round())}/次',
            style: type.metaMono.copyWith(
              fontSize: 10.5,
              color: tokens.inkMuted,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _KpiCostCard extends StatelessWidget {
  const _KpiCostCard({
    required this.snapshot,
    required this.settings,
    required this.onOpenPricing,
  });

  final UsageAnalyticsSnapshot snapshot;
  final AppSettings settings;
  final VoidCallback onOpenPricing;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final cost = snapshot.estimatedCost;
    final projected = snapshot.projectedMonthlyCost;

    return DejavuSurface(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text('估算费用 · 消耗速率', style: type.microCaps),
          const SizedBox(height: 8),
          if (cost == null) ...<Widget>[
            Text(
              '未设单价',
              style: type.metaMono.copyWith(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: tokens.inkSecondary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '配置单价后显示估值',
              style: type.metaMono.copyWith(
                fontSize: 10.5,
                color: tokens.inkMuted,
              ),
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: InkWell(
                key: const Key('usage_quick_set_pricing'),
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                onTap: onOpenPricing,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(
                    '设置单价 →',
                    style: type.metaMono.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: tokens.accentAi,
                    ),
                  ),
                ),
              ),
            ),
          ] else ...<Widget>[
            Text(
              _formatUsd(cost),
              key: const Key('usage_kpi_cost'),
              style: type.metaMono.copyWith(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: tokens.semanticPositive,
              ),
            ),
            const SizedBox(height: 6),
            if (projected != null)
              Text(
                '按当前日均月末预计 ${_formatUsd(projected)}',
                style: type.metaMono.copyWith(
                  fontSize: 10.5,
                  color: tokens.inkSecondary,
                ),
              ),
            const SizedBox(height: 4),
            Text(
              '单价 \$${(settings.inputPricePerMillion ?? 0).toStringAsFixed(2)} / \$${(settings.outputPricePerMillion ?? 0).toStringAsFixed(2)} (1M)',
              style: type.metaMono.copyWith(
                fontSize: 10,
                color: tokens.inkMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _KpiCacheEfficiencyCard extends StatelessWidget {
  const _KpiCacheEfficiencyCard({required this.snapshot});

  final UsageAnalyticsSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final pct = (snapshot.cacheHitRate * 100).toStringAsFixed(1);

    return DejavuSurface(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text('PROMPT CACHE 命中', style: type.microCaps),
          const SizedBox(height: 8),
          Text(
            snapshot.hasCachedTokenTelemetry ? '$pct%' : '—',
            key: const Key('usage_kpi_cache_hit'),
            style: type.metaMono.copyWith(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: snapshot.hasCachedTokenTelemetry
                  ? tokens.semanticPositive
                  : tokens.inkMuted,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            snapshot.hasCachedTokenTelemetry
                ? '命中 ${formatCompactTokens(snapshot.cachedTokens)} tok${snapshot.cacheSavingsCost != null ? ' · 约省 ${_formatUsd(snapshot.cacheSavingsCost!)}' : ''}'
                : '当前端点未回传 cached_tokens',
            style: type.metaMono.copyWith(
              fontSize: 10.5,
              color: snapshot.hasCachedTokenTelemetry
                  ? tokens.inkSecondary
                  : tokens.inkMuted,
              height: 1.4,
            ),
          ),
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
    final pct = limit <= 0 ? 0 : (used * 100 / limit).round();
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
                  limit > 0
                      ? '${formatGroupedInt(used)} / ${formatGroupedInt(limit)} tok ($pct%)'
                      : '${formatGroupedInt(used)} tok（无上限）',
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
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 10,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final tickLeft = constraints.maxWidth * 0.8;
              return Stack(
                alignment: Alignment.centerLeft,
                children: <Widget>[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(
                      DejavuThemeTokens.rPill,
                    ),
                    child: Container(
                      height: 6,
                      width: double.infinity,
                      color: tokens.bgSubtle,
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: ratio,
                        child: ColoredBox(color: barColor),
                      ),
                    ),
                  ),
                  if (limit > 0)
                    Positioned(
                      left: tickLeft.clamp(0.0, constraints.maxWidth - 1.5),
                      top: 0,
                      bottom: 0,
                      child: Container(width: 1.5, color: tokens.borderStrong),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _GuardrailEditorForm extends StatelessWidget {
  const _GuardrailEditorForm({
    required this.dailyCtrl,
    required this.monthlyCtrl,
    required this.inPriceCtrl,
    required this.outPriceCtrl,
    required this.onChangedLive,
    required this.onApply,
    required this.savedNotice,
  });

  final TextEditingController dailyCtrl;
  final TextEditingController monthlyCtrl;
  final TextEditingController inPriceCtrl;
  final TextEditingController outPriceCtrl;
  final VoidCallback onChangedLive;
  final VoidCallback onApply;
  final String? savedNotice;

  Widget _field(
    BuildContext context, {
    required Key fieldKey,
    required String label,
    required TextEditingController controller,
    required String hint,
  }) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: type.uiLabel.copyWith(
            fontSize: 11.5,
            color: tokens.inkSecondary,
          ),
        ),
        const SizedBox(height: 4),
        TextField(
          key: fieldKey,
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => onChangedLive(),
          style: type.metaMono.copyWith(fontSize: 13, color: tokens.inkPrimary),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(color: tokens.inkMuted, fontSize: 12),
            filled: true,
            fillColor: tokens.bgSubtle,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 9,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              borderSide: BorderSide(color: tokens.borderSubtle),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              borderSide: BorderSide(color: tokens.borderSubtle),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              borderSide: BorderSide(color: tokens.accentAi, width: 1.3),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Theme(
      data: DejavuThemeFactory.studioEditorTheme(context),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final twoCol = constraints.maxWidth >= 320;
          final daily = _field(
            context,
            fieldKey: const Key('usage_daily_limit_field'),
            label: '日预算上限 (tok)',
            controller: dailyCtrl,
            hint: '300000',
          );
          final monthly = _field(
            context,
            fieldKey: const Key('usage_monthly_limit_field'),
            label: '月预算上限 (tok)',
            controller: monthlyCtrl,
            hint: '5000000',
          );
          final inPrice = _field(
            context,
            fieldKey: const Key('usage_input_price_field'),
            label: '输入单价 (\$/1M)',
            controller: inPriceCtrl,
            hint: '例如 2.5',
          );
          final outPrice = _field(
            context,
            fieldKey: const Key('usage_output_price_field'),
            label: '输出单价 (\$/1M)',
            controller: outPriceCtrl,
            hint: '例如 10.0',
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (twoCol) ...<Widget>[
                Row(
                  children: <Widget>[
                    Expanded(child: daily),
                    const SizedBox(width: 10),
                    Expanded(child: monthly),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(child: inPrice),
                    const SizedBox(width: 10),
                    Expanded(child: outPrice),
                  ],
                ),
              ] else ...<Widget>[
                daily,
                const SizedBox(height: 8),
                monthly,
                const SizedBox(height: 8),
                inPrice,
                const SizedBox(height: 8),
                outPrice,
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  EditorialButton(
                    key: const Key('usage_apply_guardrails'),
                    label: '应用护栏与单价',
                    icon: FLucideIcons.check,
                    compact: true,
                    variant: EditorialButtonVariant.ai,
                    onPressed: onApply,
                  ),
                  if (savedNotice != null)
                    Text(
                      savedNotice!,
                      style: type.metaMono.copyWith(
                        fontSize: 11,
                        color: tokens.semanticPositive,
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _DailyStackedTrendCard extends StatelessWidget {
  const _DailyStackedTrendCard({
    required this.series,
    required this.selectedIndex,
    required this.onSelectIndex,
  });

  final List<DailyUsagePoint> series;
  final int? selectedIndex;
  final ValueChanged<int> onSelectIndex;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    if (series.isEmpty) return const SizedBox.shrink();

    final idx = (selectedIndex ?? (series.length - 1)).clamp(
      0,
      series.length - 1,
    );
    final selected = series[idx];
    final maxTotal = series.fold<int>(
      0,
      (prev, item) => math.max(prev, item.totalTokens),
    );

    return DejavuSurface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text('近 14 日消耗趋势', style: type.microCaps),
          const SizedBox(height: 8),
          Container(
            key: const Key('usage_trend_readout'),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: tokens.bgSubtle,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(color: tokens.borderSubtle),
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 2,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text(
                  '${selected.dateKey} · ${selected.requestCount} 次',
                  style: type.metaMono.copyWith(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkPrimary,
                  ),
                ),
                Text(
                  selected.totalTokens > 0
                      ? '入 ${formatCompactTokens(selected.uncachedPromptTokens)} · 缓 ${formatCompactTokens(selected.cachedTokens)} · 出 ${formatCompactTokens(selected.completionTokens)}'
                      : '无 AI 消耗',
                  style: type.metaMono.copyWith(
                    fontSize: 10.5,
                    color: selected.totalTokens > 0
                        ? tokens.accentAi
                        : tokens.inkMuted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 92,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                for (var i = 0; i < series.length; i++) ...<Widget>[
                  if (i > 0) const SizedBox(width: 4),
                  Expanded(
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      onEnter: (_) => onSelectIndex(i),
                      child: GestureDetector(
                        key: ValueKey<String>('usage_day_bar_$i'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          unawaited(HapticFeedback.selectionClick());
                          onSelectIndex(i);
                        },
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: FractionallySizedBox(
                            heightFactor:
                                maxTotal <= 0 || series[i].totalTokens == 0
                                ? 0.06
                                : (0.10 +
                                          0.90 *
                                              (series[i].totalTokens /
                                                  maxTotal))
                                      .clamp(0.10, 1.0),
                            child: Container(
                              decoration: BoxDecoration(
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(2.5),
                                ),
                                border: i == idx
                                    ? Border.all(
                                        color: tokens.inkPrimary,
                                        width: 1.2,
                                      )
                                    : null,
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: series[i].totalTokens <= 0
                                  ? ColoredBox(
                                      color: tokens.borderSubtle.withValues(
                                        alpha: 0.7,
                                      ),
                                    )
                                  : Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: <Widget>[
                                        if (series[i].completionTokens > 0)
                                          Expanded(
                                            flex: series[i].completionTokens,
                                            child: ColoredBox(
                                              color: tokens.accentPrimary,
                                            ),
                                          ),
                                        if (series[i].cachedTokens > 0)
                                          Expanded(
                                            flex: series[i].cachedTokens,
                                            child: ColoredBox(
                                              color: tokens.semanticPositive,
                                            ),
                                          ),
                                        if (series[i].uncachedPromptTokens > 0)
                                          Expanded(
                                            flex:
                                                series[i].uncachedPromptTokens,
                                            child: ColoredBox(
                                              color: tokens.accentAi,
                                            ),
                                          ),
                                      ],
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text(
                series.first.dateKey.substring(5),
                style: type.metaMono.copyWith(
                  fontSize: 10,
                  color: tokens.inkMuted,
                ),
              ),
              Text(
                series[series.length ~/ 2].dateKey.substring(5),
                style: type.metaMono.copyWith(
                  fontSize: 10,
                  color: tokens.inkMuted,
                ),
              ),
              Text(
                series.last.dateKey.substring(5),
                style: type.metaMono.copyWith(
                  fontSize: 10,
                  color: tokens.inkMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: <Widget>[
              _LegendDot(color: tokens.accentAi, label: '未缓存输入'),
              _LegendDot(color: tokens.semanticPositive, label: '缓存命中'),
              _LegendDot(color: tokens.accentPrimary, label: '模型输出'),
            ],
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: type.metaMono.copyWith(fontSize: 10, color: tokens.inkMuted),
        ),
      ],
    );
  }
}

class _UsageBreakdownCard extends StatelessWidget {
  const _UsageBreakdownCard({
    required this.snapshot,
    required this.activeTab,
    required this.showAllFeatures,
    required this.onSelectTab,
    required this.onToggleShowAll,
  });

  final UsageAnalyticsSnapshot snapshot;
  final _BreakdownTab activeTab;
  final bool showAllFeatures;
  final ValueChanged<_BreakdownTab> onSelectTab;
  final VoidCallback onToggleShowAll;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    final visibleFeatures = showAllFeatures
        ? snapshot.byFeature
        : snapshot.byFeature.where((f) => !f.hiddenByDefault).toList();
    final hiddenCount = snapshot.byFeature.length - visibleFeatures.length;

    return DejavuSurface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          EditorialSegmentedControl<_BreakdownTab>(
            key: const Key('usage_breakdown_tab_control'),
            compact: true,
            maxLabelLines: 2,
            segments: const <EditorialSegment<_BreakdownTab>>[
              EditorialSegment(value: _BreakdownTab.feature, label: '按功能分布'),
              EditorialSegment(value: _BreakdownTab.model, label: '按模型对比'),
            ],
            selected: activeTab,
            onChanged: onSelectTab,
          ),
          const SizedBox(height: 12),
          if (activeTab == _BreakdownTab.feature) ...<Widget>[
            if (hiddenCount > 0 || showAllFeatures)
              Align(
                alignment: Alignment.centerRight,
                child: InkWell(
                  key: const Key('usage_toggle_zero_features'),
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                  onTap: onToggleShowAll,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    child: Text(
                      showAllFeatures ? '隐藏 0 次与探针项' : '显示全部 (+$hiddenCount)',
                      style: type.metaMono.copyWith(
                        fontSize: 10.5,
                        color: tokens.accentAi,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 6),
            if (visibleFeatures.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  '当前时间范围暂无功能调用记录。',
                  style: type.quoteBody.copyWith(color: tokens.inkMuted),
                ),
              )
            else
              for (final item in visibleFeatures) ...<Widget>[
                _HorizontalShareRow(
                  title: _featureLabel(item.feature),
                  trailing:
                      '${item.requestCount} 次 · ${formatCompactTokens(item.totalTokens)} tok',
                  costText: item.estimatedCost != null && item.totalTokens > 0
                      ? _formatUsd(item.estimatedCost!)
                      : null,
                  share: item.share,
                  barColor: item.isDebugFeature
                      ? tokens.inkMuted
                      : tokens.accentAi,
                ),
                const SizedBox(height: 8),
              ],
          ] else ...<Widget>[
            if (snapshot.byModel.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  '当前时间范围暂无模型调用记录。',
                  style: type.quoteBody.copyWith(color: tokens.inkMuted),
                ),
              )
            else
              for (final item in snapshot.byModel) ...<Widget>[
                _HorizontalShareRow(
                  title: item.model,
                  badge: item.provider,
                  trailing:
                      '${item.requestCount} 次 · ${(item.share * 100).round()}% · ${formatCompactTokens(item.totalTokens)}',
                  costText: item.estimatedCost != null
                      ? _formatUsd(item.estimatedCost!)
                      : null,
                  share: item.share,
                  barColor: tokens.accentAi,
                ),
                const SizedBox(height: 8),
              ],
          ],
        ],
      ),
    );
  }
}

class _HorizontalShareRow extends StatelessWidget {
  const _HorizontalShareRow({
    required this.title,
    required this.trailing,
    required this.share,
    required this.barColor,
    this.badge,
    this.costText,
  });

  final String title;
  final String trailing;
  final double share;
  final Color barColor;
  final String? badge;
  final String? costText;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          spacing: 6,
          runSpacing: 2,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Flexible(
                  child: Text(
                    title,
                    style: type.uiLabel.copyWith(
                      fontSize: 12.5,
                      color: tokens.inkPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (badge != null && badge!.isNotEmpty) ...<Widget>[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.bgSubtle,
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rXs,
                      ),
                    ),
                    child: Text(
                      badge!,
                      style: type.metaMono.copyWith(
                        fontSize: 9.5,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            Wrap(
              spacing: 6,
              children: <Widget>[
                Text(
                  trailing,
                  style: type.metaMono.copyWith(
                    fontSize: 11,
                    color: tokens.inkSecondary,
                  ),
                ),
                if (costText != null)
                  Text(
                    costText!,
                    style: type.metaMono.copyWith(
                      fontSize: 11,
                      color: tokens.semanticPositive,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
          child: Container(
            height: 4,
            color: tokens.bgSubtle,
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: share.clamp(0.0, 1.0),
              child: ColoredBox(color: barColor),
            ),
          ),
        ),
      ],
    );
  }
}
