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
import 'model_price_panel.dart';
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

String _featureLabel(AiFeature feature) => switch (feature) {
  AiFeature.imageReading => 'AI 读图',
  AiFeature.composerAssist => '书写坞 AI 助手',
  AiFeature.prePostDuplicateCheck => '发帖前搜论坛判重',
  AiFeature.priceLookup => '模型查价（归档）',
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

class _UsageLedgerCardState extends ConsumerState<UsageLedgerCard>
    with PricingEscape<UsageLedgerCard> {
  @override
  bool dismissPricing() {
    if (!_editingGuardrails) return false;
    setState(() => _editingGuardrails = false);
    return true;
  }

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
  bool? _costView;
  Object? _analyticsKey;
  late UsageAnalyticsSnapshot _snapshot;
  late UsageTotals _history;
  PricingCurrency? _trendCurrency;
  final GlobalKey _guardrailKey = GlobalKey();
  final GlobalKey _priceAnchor = GlobalKey();
  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  DateTime _startDate() {
    final nowLocal = DateTime.now();
    final today = DateTime(nowLocal.year, nowLocal.month, nowLocal.day);
    final monthStart = DateTime(today.year, today.month, 1);
    final seriesStart = DateTime(today.year, today.month, today.day - 13);
    final fetchStart = seriesStart.isBefore(monthStart)
        ? seriesStart
        : monthStart;
    return fetchStart.toUtc();
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    final ledger = ref.read(usageLedgerProvider);
    try {
      final records = await ledger.exportRecords(fromInclusive: _startDate());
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

  void _openGuardrailEditor({bool price = false}) {
    setState(() {
      _editingGuardrails = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = (price ? _priceAnchor : _guardrailKey).currentContext;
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

  Future<void> _exportCsv() async {
    setState(() {
      _exporting = true;
      _exportedPath = null;
      _exportError = null;
    });
    try {
      final ledger = ref.read(usageLedgerProvider);
      final records = await ledger.exportRecords();
      if (!mounted) return;
      final csv = encodeUsageCsv(
        records,
        budget: ref.read(appSettingsProvider).toBudgetConfig(),
      );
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

    final key = (
      _records,
      _range,
      settings.modelPricingOverrides,
      settings.modelsDevCatalogCache,
      settings.llmBaseUrl,
      settings.llmModel,
      settings.inputPricePerMillion,
      settings.outputPricePerMillion,
      UsageAnalyticsAggregator.formatLocalDateKey(DateTime.now()),
    );
    if (_analyticsKey != key) {
      _snapshot = _aggregator.aggregate(
        _records,
        range: _range,
        budget: budget,
      );
      _history = UsageTotals(
        promptTokens: _records.fold(
          0,
          (n, r) => n + math.max(0, r.promptTokens),
        ),
        cachedTokens: _records.fold(
          0,
          (n, r) =>
              n + (r.cachedTokens ?? 0).clamp(0, math.max(0, r.promptTokens)),
        ),
        completionTokens: _records.fold(
          0,
          (n, r) => n + math.max(0, r.completionTokens),
        ),
      );
      _analyticsKey = key;
    }
    final snapshot = _snapshot;
    final active = budget.activeModelPricing;
    final preferred = active?.currency;
    final billing = budget.guardrailMode == BudgetGuardrailMode.cost;
    final costView =
        _costView ??
        (active?.source != ModelPricingSource.localFree &&
            (active != null ||
                snapshot.costByCurrency.isNotEmpty ||
                settings.modelPricingOverrides.isNotEmpty));
    final enabled = !billing || (active != null && !active.isFree);
    final dayUsed = billing
        ? snapshot.todayCostByCurrency[preferred] ?? 0.0
        : snapshot.todayTokens;
    final monthUsed = billing
        ? snapshot.monthCostByCurrency[preferred] ?? 0.0
        : snapshot.monthTokens;
    final dayLimit = billing ? budget.dailyCostLimit : budget.dailyTokenLimit;
    final monthLimit = billing
        ? budget.monthlyCostLimit
        : budget.monthlyTokenLimit;
    final dayRatio = enabled && dayLimit > 0 ? dayUsed / dayLimit : 0.0;
    final monthRatio = enabled && monthLimit > 0 ? monthUsed / monthLimit : 0.0;
    final translator = active == null
        ? null
        : BudgetTranslationHelper(
            active,
            promptTokens: _history.promptTokens,
            cachedTokens: _history.cachedTokens,
            completionTokens: _history.completionTokens,
          );
    String? reference(num used, CurrencyAmounts costs) {
      if (!billing) {
        return costs.isEmpty ? null : costs.formatted(preferred: preferred);
      }
      final count = translator?.tokensForCost(used.toDouble());
      return count == null ? null : '≈ ${formatCompactTokens(count)} tok';
    }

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
              EditorialSegmentedControl<bool>(
                key: const Key('usage_perspective'),
                activeColor: tokens.accentAi,
                compact: true,
                maxLabelLines: 2,
                segments: const [
                  EditorialSegment(value: true, label: '费用视角'),
                  EditorialSegment(value: false, label: 'Token 视角'),
                ],
                selected: costView,
                onChanged: (v) => setState(() => _costView = v),
              ),
              if (snapshot.costByCurrency.length > 1)
                Text(
                  '多币种独立统计 · 不做汇兑',
                  style: type.metaMono.copyWith(color: tokens.inkMuted),
                ),
              const SizedBox(height: 8),
              EditorialSegmentedControl<UsageTimeRange>(
                activeColor: tokens.accentAi,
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
              unit: billing ? '费用' : 'Token',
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
              final usage = _KpiCostCard(
                snapshot: snapshot,
                preferred: preferred,
                showTokens: costView,
                onOpenPricing: _openGuardrailEditor,
              );
              final cardTokens = costView
                  ? usage
                  : _KpiTotalTokensCard(snapshot: snapshot);
              final cardCost = costView
                  ? _KpiCostCard(
                      snapshot: snapshot,
                      preferred: preferred,
                      projection: true,
                      onOpenPricing: _openGuardrailEditor,
                    )
                  : usage;
              final cardCache = _KpiCacheEfficiencyCard(
                snapshot: snapshot,
                costView: costView,
                preferred: preferred,
              );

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
                    Text(
                      '预算水位护栏 · ${billing ? "按金额${preferred == null ? '' : ' (${preferred.code})'}" : "按 Token"}',
                      style: type.microCaps,
                    ),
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
                        });
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (billing && active == null)
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: tokens.semanticWarningSoft,
                      border: Border.all(color: tokens.semanticWarningBorder),
                    ),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        Text(
                          '当前模型尚未设单价，金额护栏暂不生效',
                          style: type.uiLabel.copyWith(
                            color: tokens.semanticWarning,
                          ),
                        ),
                        EditorialButton(
                          label: '改用 Token 护栏',
                          compact: true,
                          variant: EditorialButtonVariant.subtle,
                          onPressed: () => ref
                              .read(appSettingsProvider.notifier)
                              .setGuardrails(mode: BudgetGuardrailMode.tokens),
                        ),
                        EditorialButton(
                          label: '设置单价',
                          compact: true,
                          variant: EditorialButtonVariant.ai,
                          onPressed: () => _openGuardrailEditor(price: true),
                        ),
                      ],
                    ),
                  )
                else if (!enabled)
                  Text(
                    '当前模型免费，金额护栏暂不生效',
                    style: type.uiLabel.copyWith(color: tokens.inkMuted),
                  )
                else ...[
                  _BudgetMeterRow(
                    label: '今日预算',
                    used: dayUsed,
                    limit: dayLimit,
                    currency: billing ? preferred : null,
                    trailingExtra: reference(
                      dayUsed,
                      snapshot.todayCostByCurrency,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _BudgetMeterRow(
                    label: '本月预算',
                    used: monthUsed,
                    limit: monthLimit,
                    currency: billing ? preferred : null,
                    trailingExtra: reference(
                      monthUsed,
                      snapshot.monthCostByCurrency,
                    ),
                  ),
                  if (billing &&
                      snapshot.monthCostByCurrency.keys.any(
                        (c) => c != preferred,
                      ))
                    Text(
                      '金额护栏仅统计当前模型同币种消费',
                      style: type.uiLabel.copyWith(
                        color: tokens.inkMuted,
                        fontSize: 12,
                      ),
                    ),
                ],
                if (_editingGuardrails) ...<Widget>[
                  const SizedBox(height: 14),
                  Divider(height: 1, color: tokens.borderSubtle),
                  const SizedBox(height: 14),
                  _GuardrailEditorForm(
                    priceAnchor: _priceAnchor,
                    key: ValueKey((
                      billing,
                      settings.llmBaseUrl,
                      settings.llmModel,
                    )),
                    settings: settings,
                    snapshot: snapshot,
                    translator: translator,
                    onApplied: widget.onBudgetChanged,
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
                costView: costView,
                currency: _trendCurrency ?? preferred,
                onCurrency: (v) => setState(() => _trendCurrency = v),
                selectedIndex: _selectedSeriesIndex,
                onSelectIndex: (idx) =>
                    setState(() => _selectedSeriesIndex = idx),
              );
              final breakdownCard = _UsageBreakdownCard(
                snapshot: snapshot,
                activeTab: _breakdownTab,
                costView: costView,
                preferred: preferred,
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
    required this.unit,
    required this.onAdjust,
  });

  final bool exceeded;
  final double dayRatio;
  final double monthRatio;
  final String unit;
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
        ? '$scope $unit 预算已达 $pct%（已触及上限，新请求将被护栏拦截）'
        : '$scope $unit 预算已使用 $pct%';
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
    required this.preferred,
    required this.onOpenPricing,
    this.projection = false,
    this.showTokens = false,
  });
  final UsageAnalyticsSnapshot snapshot;
  final PricingCurrency? preferred;
  final VoidCallback onOpenPricing;
  final bool projection, showTokens;
  @override
  Widget build(BuildContext context) {
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final costs = projection
        ? snapshot.projectedMonthlyCostByCurrency
        : snapshot.costByCurrency;
    final main = costs.containsKey(preferred)
        ? preferred
        : costs.keys.firstOrNull;
    final mono = type.metaMono.copyWith(fontSize: 11, color: t.inkMuted);
    return DejavuSurface(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(projection ? '月末预计' : '估算费用', style: type.microCaps),
          const SizedBox(height: 8),
          if (main != null) ...[
            Text(
              main.formatAmount(costs[main]!),
              key: Key(projection ? 'usage_projection' : 'usage_kpi_cost'),
              style: mono.copyWith(
                fontSize: 22,
                color: t.semanticPositive,
                fontWeight: FontWeight.w700,
              ),
            ),
            for (final e in costs.entries)
              if (e.key != main)
                Text(
                  '+ ${e.key.formatAmount(e.value)}',
                  style: mono.copyWith(color: t.semanticPositive, fontSize: 14),
                ),
            const SizedBox(height: 6),
            if (projection)
              Text(
                '日均 ${snapshot.dailyAverageByCurrency.formatted(preferred: preferred)}',
                style: mono,
              ),
          ] else if (!projection && preferred == null) ...[
            Text('未设单价', style: type.uiLabel.copyWith(color: t.inkMuted)),
            EditorialButton(
              key: const Key('usage_quick_set_pricing'),
              label: '设置单价',
              compact: true,
              variant: EditorialButtonVariant.subtle,
              onPressed: onOpenPricing,
            ),
          ] else
            Text(snapshot.requestCount > 0 ? '暂无计价记录' : '暂无消耗', style: mono),
          if (!projection && main != null && snapshot.unpricedRequestCount > 0)
            Text('另有 ${snapshot.unpricedRequestCount} 次未计价', style: mono),
          if (showTokens)
            Wrap(
              spacing: 4,
              children: [
                Text(
                  formatCompactTokens(snapshot.totalTokens),
                  key: const Key('usage_kpi_total_tokens'),
                  style: mono,
                ),
                Text('tok · ${snapshot.requestCount} 次请求', style: mono),
              ],
            ),
        ],
      ),
    );
  }
}

class _KpiCacheEfficiencyCard extends StatelessWidget {
  const _KpiCacheEfficiencyCard({
    required this.snapshot,
    required this.costView,
    required this.preferred,
  });
  final bool costView;
  final PricingCurrency? preferred;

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
          Text(
            costView ? 'Prompt Cache 省钱' : 'PROMPT CACHE 命中',
            style: type.microCaps,
          ),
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
          if (snapshot.cacheSavingsByCurrency.isNotEmpty)
            Text(
              '已省 ${snapshot.cacheSavingsByCurrency.formatted(preferred: preferred)}',
              style: type.metaMono.copyWith(color: tokens.semanticPositive),
            ),
          const SizedBox(height: 6),
          Text(
            snapshot.hasCachedTokenTelemetry
                ? '命中 ${formatCompactTokens(snapshot.cachedTokens)} tok'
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
    this.currency,
  });

  final String label;
  final num used, limit;
  final PricingCurrency? currency;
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
                  currency != null
                      ? '${currency!.formatAmount(used.toDouble())}${limit > 0 ? ' / ${currency!.formatAmount(limit.toDouble())} ($pct%)' : '（无上限）'}'
                      : limit > 0
                      ? '${formatGroupedInt(used.toInt())} / ${formatGroupedInt(limit.toInt())} tok ($pct%)'
                      : '${formatGroupedInt(used.toInt())} tok（无上限）',
                  style: type.metaMono.copyWith(
                    color: ratio >= 0.8
                        ? barColor
                        : currency != null
                        ? tokens.semanticPositive
                        : tokens.inkSecondary,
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

class _GuardrailEditorForm extends ConsumerStatefulWidget {
  const _GuardrailEditorForm({
    super.key,
    required this.settings,
    required this.snapshot,
    required this.translator,
    required this.priceAnchor,
    required this.onApplied,
  });
  final AppSettings settings;
  final UsageAnalyticsSnapshot snapshot;
  final BudgetTranslationHelper? translator;
  final GlobalKey priceAnchor;
  final VoidCallback? onApplied;
  @override
  ConsumerState<_GuardrailEditorForm> createState() =>
      _GuardrailEditorFormState();
}

class _GuardrailEditorFormState extends ConsumerState<_GuardrailEditorForm> {
  bool get cost =>
      widget.settings.budgetGuardrailMode == BudgetGuardrailMode.cost;
  late final daily = TextEditingController(
    text: cost
        ? '${widget.settings.dailyCostLimit}'
        : '${widget.settings.dailyTokenLimit}',
  );
  late final monthly = TextEditingController(
    text: cost
        ? '${widget.settings.monthlyCostLimit}'
        : '${widget.settings.monthlyTokenLimit}',
  );
  bool history = false, confirmed = false;
  @override
  void dispose() {
    daily.dispose();
    monthly.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_GuardrailEditorForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (cost &&
        oldWidget.settings.monthlyCostLimit !=
            widget.settings.monthlyCostLimit &&
        (parseUnitPrice(monthly.text) ?? 0) !=
            widget.settings.monthlyCostLimit) {
      monthly.text = '${widget.settings.monthlyCostLimit}';
    }
  }

  void update({bool day = false}) {
    final ctrl = ref.read(appSettingsProvider.notifier);
    if (cost) {
      unawaited(
        ctrl.setGuardrails(
          dailyCost: day ? parseUnitPrice(daily.text) ?? 0 : null,
          monthlyCost: day ? null : parseUnitPrice(monthly.text) ?? 0,
        ),
      );
    } else {
      unawaited(
        ctrl.setGuardrails(
          dailyTokens: int.tryParse(daily.text) ?? 0,
          monthlyTokens: int.tryParse(monthly.text) ?? 0,
        ),
      );
    }
    setState(() => confirmed = false);
  }

  String translation(TextEditingController c, String unit) {
    final helper = widget.translator;
    if (helper == null) return '设置单价后可换算';
    final value = parseUnitPrice(c.text) ?? 0;
    if (value == 0) return '不设上限';
    if (!cost) {
      return '按当前模型约合 ${helper.pricing.currency.formatAmount(helper.costForTokens(value))} / $unit';
    }
    final count = helper.tokensForCost(value);
    if (count == null) return '当前模型免费';
    return '≈ ${formatCompactTokens(count)} tok · 约 ${helper.summariesForTokens(count)} 篇长帖总结';
  }

  @override
  Widget build(BuildContext context) {
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final s = widget.settings;
    final currency = s.activeModelPricing?.currency;
    final priceKeys = <String>{
      ...s.endpointPricing.keys,
      ...s.modelPricingOverrides.keys,
    };
    for (final m in widget.snapshot.byModel) {
      final preset = LlmEndpointPreset.all
          .where((p) => p.id == m.provider)
          .firstOrNull;
      final provider = preset != null && preset.baseUrl.isNotEmpty
          ? preset.baseUrl
          : m.provider;
      priceKeys.add(modelPricingKey(provider, m.model));
    }
    final rule = Divider(color: t.borderSubtle, height: 25);
    Widget limitField(bool day) {
      final c = day ? daily : monthly;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PriceNumberField(
            fieldKey: Key(
              day ? 'usage_daily_limit_field' : 'usage_monthly_limit_field',
            ),
            controller: c,
            label: day ? '每日上限' : '每月上限',
            onChanged: () => update(day: day),
            whole: !cost,
            prefix: cost ? currency?.symbol : null,
            suffix: cost ? null : 'tok',
          ),
          const SizedBox(height: 5),
          Text(
            translation(c, day ? '日' : '月'),
            style: type.metaMono.copyWith(color: t.inkMuted, fontSize: 11),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('护栏方式', style: type.microCaps),
        const SizedBox(height: 8),
        EditorialSegmentedControl<BudgetGuardrailMode>(
          activeColor: t.accentAi,
          compact: true,
          maxLabelLines: 2,
          segments: const [
            EditorialSegment(value: BudgetGuardrailMode.cost, label: '按金额（推荐）'),
            EditorialSegment(
              value: BudgetGuardrailMode.tokens,
              label: '按 Token',
            ),
          ],
          selected: s.budgetGuardrailMode,
          onChanged: (v) =>
              ref.read(appSettingsProvider.notifier).setGuardrails(mode: v),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 5,
          runSpacing: 5,
          children: [
            if (cost && currency != null)
              for (final amount in currency.monthlyBudgets)
                EditorialButton(
                  compact: true,
                  monospace: true,
                  label: '${currency.symbol}$amount/月',
                  variant: EditorialButtonVariant.subtle,
                  onPressed: () {
                    monthly.text = '$amount';
                    update();
                  },
                ),
            if (!cost)
              for (final (d, m) in [
                (100000, 1000000),
                (300000, 5000000),
                (1000000, 15000000),
              ])
                EditorialButton(
                  monospace: true,
                  label: '${d ~/ 1000}k · ${m ~/ 1000000}M',
                  compact: true,
                  variant: EditorialButtonVariant.subtle,
                  onPressed: () {
                    daily.text = '$d';
                    monthly.text = '$m';
                    update();
                  },
                ),
          ],
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, box) =>
              box.maxWidth > MediaQuery.textScalerOf(context).scale(380)
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: limitField(true)),
                    const SizedBox(width: 10),
                    Expanded(child: limitField(false)),
                  ],
                )
              : Column(
                  children: [
                    limitField(true),
                    const SizedBox(height: 10),
                    limitField(false),
                  ],
                ),
        ),
        Text(
          '长帖总结按每篇 24,000 tok 估算',
          style: type.metaMono.copyWith(color: t.inkMuted, fontSize: 11),
        ),
        rule,
        Text(
          '当前模型单价 · ${s.llmModel}',
          key: widget.priceAnchor,
          style: type.metaMono,
        ),
        const SizedBox(height: 8),
        ModelPricePanel(
          endpoint: s.llmBaseUrl,
          model: s.llmModel,
          providerId: s.llmPresetId,
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            EditorialButton(
              key: const Key('usage_apply_guardrails'),
              label: '确认设置',
              compact: true,
              variant: EditorialButtonVariant.ai,
              onPressed: () {
                FocusScope.of(context).unfocus();
                widget.onApplied?.call();
                setState(() => confirmed = true);
              },
            ),
            Text(
              confirmed ? '预算护栏与单价已实时生效' : '修改即时生效 · 0 表示无上限',
              style: type.metaMono.copyWith(
                color: confirmed ? t.semanticPositive : t.inkMuted,
                fontSize: 11,
              ),
            ),
          ],
        ),
        rule,
        Align(
          alignment: Alignment.centerLeft,
          child: EditorialButton(
            monospace: true,
            label: '已记录历史模型单价（${priceKeys.length}）',
            compact: true,
            variant: EditorialButtonVariant.ghost,
            icon: history ? FLucideIcons.chevronUp : FLucideIcons.chevronDown,
            onPressed: () => setState(() => history = !history),
          ),
        ),
        if (history)
          for (final key in priceKeys) ...[
            const SizedBox(height: 10),
            Text(
              '${key.split('|').last} · ${key.split('|').first}',
              style: type.metaMono.copyWith(color: t.inkSecondary),
            ),
            ModelPricePanel(
              key: ValueKey(key),
              endpoint: key.split('|').first,
              model: key.split('|').last,
              history: true,
            ),
          ],
      ],
    );
  }
}

class _DailyStackedTrendCard extends StatelessWidget {
  const _DailyStackedTrendCard({
    required this.series,
    required this.costView,
    required this.currency,
    required this.onCurrency,
    required this.selectedIndex,
    required this.onSelectIndex,
  });

  final List<DailyUsagePoint> series;
  final bool costView;
  final PricingCurrency? currency;
  final ValueChanged<PricingCurrency> onCurrency;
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
    final currencies = {for (final day in series) ...day.costByCurrency.keys};
    final selectedCurrency = currencies.contains(currency)
        ? currency
        : currencies.firstOrNull;
    double amount(DailyUsagePoint d) => costView
        ? d.costByCurrency[selectedCurrency] ?? 0
        : d.totalTokens.toDouble();
    Widget stack(DailyUsagePoint day) {
      final parts = day.costSegments[selectedCurrency];
      final values = <Color, double>{
        tokens.accentPrimary: costView
            ? parts?.output ?? 0
            : day.completionTokens.toDouble(),
        tokens.semanticPositive: costView
            ? parts?.cached ?? 0
            : day.cachedTokens.toDouble(),
        tokens.accentAi: costView
            ? parts?.input ?? 0
            : day.uncachedPromptTokens.toDouble(),
        if (costView) tokens.inkMuted: parts?.legacy ?? 0,
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final segment in values.entries)
            if (segment.value > 0)
              Expanded(
                flex: math.max(1, (1e6 * segment.value / amount(day)).round()),
                child: ColoredBox(color: segment.key),
              ),
        ],
      );
    }

    final maxTotal = series.map(amount).reduce(math.max);
    return DejavuSurface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('近 14 日消耗趋势', style: type.metaMono),
              if (costView && currencies.length > 1)
                SizedBox(
                  width: 96,
                  child: EditorialSegmentedControl<PricingCurrency>(
                    activeColor: tokens.accentAi,
                    compact: true,
                    segments: [
                      for (final c in PricingCurrency.values)
                        EditorialSegment(value: c, label: c.symbol),
                    ],
                    selected: selectedCurrency!,
                    onChanged: onCurrency,
                  ),
                ),
            ],
          ),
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
                  '${selected.dateKey} · ${selected.requestCount} 次 ${selected.costByCurrency.formatted(preferred: selectedCurrency)}',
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
                                maxTotal <= 0 || amount(series[i]) == 0
                                ? 0.06
                                : (amount(series[i]) / maxTotal).clamp(
                                    .06,
                                    1.0,
                                  ),
                            child: Opacity(
                              opacity: costView && amount(series[i]) == 0
                                  ? 0.25
                                  : 1,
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
                                child: amount(series[i]) <= 0
                                    ? ColoredBox(
                                        color: tokens.borderSubtle.withValues(
                                          alpha: 0.7,
                                        ),
                                      )
                                    : stack(series[i]),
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
              if (costView &&
                  series.any(
                    (d) => (d.costSegments[selectedCurrency]?.legacy ?? 0) > 0,
                  ))
                _LegendDot(color: tokens.inkMuted, label: '旧账本估值'),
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
    required this.costView,
    required this.preferred,
    required this.showAllFeatures,
    required this.onSelectTab,
    required this.onToggleShowAll,
  });

  final UsageAnalyticsSnapshot snapshot;
  final _BreakdownTab activeTab;
  final bool costView;
  final PricingCurrency? preferred;
  final bool showAllFeatures;
  final ValueChanged<_BreakdownTab> onSelectTab;
  final VoidCallback onToggleShowAll;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    final features = snapshot.byFeature.where(
      (f) => f.feature != AiFeature.priceLookup || !f.isZero,
    );
    final visibleFeatures = features
        .where((f) => showAllFeatures || !f.hiddenByDefault)
        .toList();
    final hiddenCount = features.length - visibleFeatures.length;

    return DejavuSurface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          EditorialSegmentedControl<_BreakdownTab>(
            key: const Key('usage_breakdown_tab_control'),
            activeColor: tokens.accentAi,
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
                  costView: costView,
                  title: _featureLabel(item.feature),
                  trailing:
                      '${item.requestCount} 次 · ${formatCompactTokens(item.totalTokens)} tok',
                  costText: item.costByCurrency.isEmpty
                      ? null
                      : item.costByCurrency.formatted(preferred: preferred),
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
                  costView: costView,
                  title: item.model,
                  badge: item.provider,
                  trailing:
                      '${item.requestCount} 次 · ${(item.share * 100).round()}% · ${formatCompactTokens(item.totalTokens)}',
                  costText: item.estimatedCost != null
                      ? item.currency!.formatAmount(item.estimatedCost!)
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
    required this.costView,
  });

  final String title;
  final String trailing;
  final double share;
  final Color barColor;
  final String? badge;
  final String? costText;
  final bool costView;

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
                  Flexible(
                    child: Container(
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
                        Uri.tryParse(badge!)?.hasAuthority == true
                            ? Uri.parse(badge!).host
                            : badge!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.metaMono.copyWith(
                          fontSize: 9.5,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            Wrap(
              spacing: 6,
              children: <Widget>[
                if (costView && costText != null)
                  Text(
                    costText!,
                    style: type.metaMono.copyWith(
                      color: tokens.semanticPositive,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                Text(
                  trailing,
                  style: type.metaMono.copyWith(
                    fontSize: 11,
                    color: tokens.inkSecondary,
                  ),
                ),
                if (!costView && costText != null)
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
