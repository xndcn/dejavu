import 'dart:math' as math;

import 'stores.dart';
import 'model_pricing.dart';

typedef CurrencyAmounts = Map<PricingCurrency, double>;

extension CurrencyTotals on CurrencyAmounts {
  double? get singleAmount => length == 1 ? values.single : null;
  String formatted({PricingCurrency? preferred}) => [
    if (preferred != null && containsKey(preferred))
      preferred.formatAmount(this[preferred]!),
    for (final e in entries)
      if (e.key != preferred) e.key.formatAmount(e.value),
  ].join(' + ');
}

void _add(CurrencyAmounts amounts, PricingCurrency currency, double value) {
  amounts[currency] = (amounts[currency] ?? 0) + value;
}

/// Time window selector for the AI Usage Analytics & Budget Ledger.
enum UsageTimeRange { today, last7Days, thisMonth }

/// Single local-calendar-day stacked token bucket for the 14-day trend chart.
final class DailyUsagePoint {
  const DailyUsagePoint({
    required this.dateKey,
    required this.uncachedPromptTokens,
    required this.cachedTokens,
    required this.completionTokens,
    required this.requestCount,
    this.costByCurrency = const {},
    this.costSegments = const {},
  });
  final CurrencyAmounts costByCurrency;
  final Map<
    PricingCurrency,
    ({double input, double cached, double output, double legacy})
  >
  costSegments;

  final String dateKey;
  final int uncachedPromptTokens;
  final int cachedTokens;
  final int completionTokens;
  final int requestCount;

  int get promptTokens => uncachedPromptTokens + cachedTokens;
  int get totalTokens => promptTokens + completionTokens;
}

/// Usage summary for a single [AiFeature].
final class FeatureUsageBreakdown {
  const FeatureUsageBreakdown({
    required this.feature,
    required this.promptTokens,
    required this.cachedTokens,
    required this.completionTokens,
    required this.requestCount,
    required this.share,
    this.estimatedCost,
    this.costByCurrency = const {},
  });
  final CurrencyAmounts costByCurrency;

  final AiFeature feature;
  final int promptTokens;
  final int cachedTokens;
  final int completionTokens;
  final int requestCount;
  final double share;
  final double? estimatedCost;

  int get totalTokens => promptTokens + completionTokens;
  bool get isZero => requestCount == 0 && totalTokens == 0;
  bool get isDebugFeature => feature == AiFeature.debugProbe;
  bool get hiddenByDefault => isZero || isDebugFeature;
}

/// Usage summary aggregated by `(provider, model)`.
final class ModelUsageBreakdown {
  const ModelUsageBreakdown({
    required this.provider,
    required this.model,
    required this.promptTokens,
    required this.cachedTokens,
    required this.completionTokens,
    required this.requestCount,
    required this.share,
    this.estimatedCost,
    this.currency,
  });
  final PricingCurrency? currency;
  final String provider;
  final String model;
  final int promptTokens;
  final int cachedTokens;
  final int completionTokens;
  final int requestCount;
  final double share;
  final double? estimatedCost;

  int get totalTokens => promptTokens + completionTokens;
}

/// Complete analytics snapshot computed purely in Dart from [UsageLedger] records.
final class UsageAnalyticsSnapshot {
  const UsageAnalyticsSnapshot({
    this.unpricedRequestCount = 0,
    required this.range,
    required this.totalTokens,
    required this.promptTokens,
    required this.uncachedPromptTokens,
    required this.completionTokens,
    required this.cachedTokens,
    required this.requestCount,
    required this.avgTokensPerRequest,
    required this.hasCachedTokenTelemetry,
    required this.cacheHitRate,
    required this.todayTokens,
    required this.monthTokens,
    required this.estimatedCost,
    required this.cacheSavingsCost,
    required this.projectedMonthlyCost,
    required this.dailySeries,
    required this.byFeature,
    required this.byModel,
    this.costByCurrency = const {},
    this.todayCostByCurrency = const {},
    this.monthCostByCurrency = const {},
    this.cacheSavingsByCurrency = const {},
    this.projectedMonthlyCostByCurrency = const {},
    this.dailyAverageByCurrency = const {},
  });
  final CurrencyAmounts costByCurrency;
  final CurrencyAmounts todayCostByCurrency;
  final CurrencyAmounts monthCostByCurrency;
  final CurrencyAmounts cacheSavingsByCurrency;
  final CurrencyAmounts projectedMonthlyCostByCurrency;
  final CurrencyAmounts dailyAverageByCurrency;

  final UsageTimeRange range;
  final int unpricedRequestCount;
  final int totalTokens;
  final int promptTokens;
  final int uncachedPromptTokens;
  final int completionTokens;
  final int cachedTokens;
  final int requestCount;
  final double avgTokensPerRequest;
  final bool hasCachedTokenTelemetry;
  final double cacheHitRate;
  final int todayTokens;
  final int monthTokens;
  final double? estimatedCost;
  final double? cacheSavingsCost;
  final double? projectedMonthlyCost;
  final List<DailyUsagePoint> dailySeries;
  final List<FeatureUsageBreakdown> byFeature;
  final List<ModelUsageBreakdown> byModel;
}

/// Pure Dart aggregator computing [UsageAnalyticsSnapshot] directly from
/// [UsageLedger.exportRecords], keeping [UsageLedger] mocks and Drift schema untouched.
final class UsageAnalyticsAggregator {
  const UsageAnalyticsAggregator({this.dailySeriesDays = 14});

  final int dailySeriesDays;

  static String formatLocalDateKey(DateTime dt) {
    final local = dt.isUtc ? dt.toLocal() : dt;
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Future<UsageAnalyticsSnapshot> loadFromLedger(
    UsageLedger ledger, {
    required UsageTimeRange range,
    required AiBudgetConfig budget,
    DateTime? now,
  }) async {
    final localNow = (now ?? DateTime.now()).toLocal();
    final today = DateTime(localNow.year, localNow.month, localNow.day);
    final monthStart = DateTime(today.year, today.month, 1);
    final seriesStart = DateTime(
      today.year,
      today.month,
      today.day - (dailySeriesDays - 1),
    );
    final fetchStart = seriesStart.isBefore(monthStart)
        ? seriesStart
        : monthStart;
    final tomorrowStart = DateTime(today.year, today.month, today.day + 1);

    final records = await ledger.exportRecords(
      fromInclusive: fetchStart.toUtc(),
      toExclusive: tomorrowStart.toUtc(),
    );
    return aggregate(records, range: range, budget: budget, now: localNow);
  }

  UsageAnalyticsSnapshot aggregate(
    List<UsageRecord> records, {
    required UsageTimeRange range,
    required AiBudgetConfig budget,
    DateTime? now,
  }) {
    final localNow = (now ?? DateTime.now()).toLocal();
    final today = DateTime(localNow.year, localNow.month, localNow.day);
    final tomorrow = DateTime(today.year, today.month, today.day + 1);
    final monthStart = DateTime(today.year, today.month, 1);
    final last7Start = DateTime(today.year, today.month, today.day - 6);
    final rangeStart = switch (range) {
      UsageTimeRange.today => today,
      UsageTimeRange.last7Days => last7Start,
      UsageTimeRange.thisMonth => monthStart,
    };
    final seriesDays = math.max(1, dailySeriesDays);
    final seriesStart = DateTime(
      today.year,
      today.month,
      today.day - (seriesDays - 1),
    );

    final daysInMonth = DateTime(today.year, today.month + 1, 0).day;
    final elapsedDaysInRange = switch (range) {
      UsageTimeRange.today => 1,
      UsageTimeRange.last7Days => 7,
      UsageTimeRange.thisMonth => math.max(1, today.day),
    };

    final costs = <PricingCurrency, double>{};
    final saved = <PricingCurrency, double>{};
    final dayCosts = <PricingCurrency, double>{};
    final monthCosts = <PricingCurrency, double>{};
    final segments =
        <
          String,
          Map<
            PricingCurrency,
            ({double input, double cached, double output, double legacy})
          >
        >{};
    final dailyCosts = <String, CurrencyAmounts>{};
    var todayTokens = 0;
    var monthTokens = 0;

    var promptTokens = 0;
    var uncachedPromptTokens = 0;
    var completionTokens = 0;
    var cachedTokens = 0;
    var requestCount = 0;
    var unpriced = 0;
    var hasCachedTokenTelemetry = false;

    final dailyUncached = <String, int>{};
    final dailyCached = <String, int>{};
    final dailyCompletion = <String, int>{};
    final dailyReqs = <String, int>{};

    final featureMap = <AiFeature, _UsageAccumulator>{
      for (final f in AiFeature.values) f: _UsageAccumulator(),
    };
    final modelMap = <String, _ModelAccumulator>{};

    for (final rec in records) {
      final localTs = rec.timestamp.toLocal();
      if (!localTs.isBefore(tomorrow)) continue;

      final p = math.max(0, rec.promptTokens);
      final c = math.max(0, rec.completionTokens);
      final rawCached = rec.cachedTokens;
      final cached = rawCached == null ? 0 : rawCached.clamp(0, p);
      final uncached = p - cached;
      final total = p + c;

      final charge = budget.charge(rec);
      if (charge != null) {
        final (:currency, :amount, :savings, :pricing) = charge;
        if (!localTs.isBefore(today)) _add(dayCosts, currency, amount);
        if (!localTs.isBefore(monthStart)) _add(monthCosts, currency, amount);
        if (!localTs.isBefore(seriesStart)) {
          final key = formatLocalDateKey(localTs);
          final group = segments.putIfAbsent(key, () => {});
          final old = group[currency];
          group[currency] = (
            input:
                (old?.input ?? 0) +
                uncached * (pricing?.inputPerMillion ?? 0) / 1e6,
            cached:
                (old?.cached ?? 0) + cached * (pricing?.cacheRate ?? 0) / 1e6,
            output:
                (old?.output ?? 0) + c * (pricing?.outputPerMillion ?? 0) / 1e6,
            legacy: (old?.legacy ?? 0) + (pricing == null ? amount : 0),
          );
          _add(dailyCosts.putIfAbsent(key, () => {}), currency, amount);
        }
        if (!localTs.isBefore(rangeStart)) {
          _add(costs, currency, amount);
          if (cached > 0) _add(saved, currency, savings);
          _add(featureMap[rec.feature]!.costs, currency, amount);
        }
      }
      if (!localTs.isBefore(today)) {
        todayTokens += total;
      }
      if (!localTs.isBefore(monthStart)) {
        monthTokens += total;
      }
      if (!localTs.isBefore(seriesStart)) {
        final key = formatLocalDateKey(localTs);
        dailyUncached[key] = (dailyUncached[key] ?? 0) + uncached;
        dailyCached[key] = (dailyCached[key] ?? 0) + cached;
        dailyCompletion[key] = (dailyCompletion[key] ?? 0) + c;
        dailyReqs[key] = (dailyReqs[key] ?? 0) + 1;
      }

      if (!localTs.isBefore(rangeStart)) {
        promptTokens += p;
        uncachedPromptTokens += uncached;
        completionTokens += c;
        cachedTokens += cached;
        requestCount += 1;
        if (charge == null) unpriced++;
        if (rawCached != null) {
          hasCachedTokenTelemetry = true;
        }

        featureMap[rec.feature]!.add(prompt: p, cached: cached, completion: c);

        final provider = rec.provider.trim().isEmpty
            ? 'custom'
            : rec.provider.trim();
        final model = rec.model.trim().isEmpty ? 'unknown' : rec.model.trim();
        final modelKey = '$provider\u0000$model';
        final acc = modelMap.putIfAbsent(
          modelKey,
          () => _ModelAccumulator(provider: provider, model: model),
        );
        if (charge != null) _add(acc.costs, charge.currency, charge.amount);
        acc.add(prompt: p, cached: cached, completion: c);
      }
    }

    final totalTokens = promptTokens + completionTokens;
    final avgTokensPerRequest = requestCount == 0
        ? 0.0
        : totalTokens / requestCount;
    final cacheHitRate = promptTokens == 0 ? 0.0 : cachedTokens / promptTokens;

    final average = costs.map((k, v) => MapEntry(k, v / elapsedDaysInRange));
    final projected = average.map((k, v) => MapEntry(k, v * daysInMonth));
    final dailySeries = <DailyUsagePoint>[];
    for (var i = 0; i < seriesDays; i++) {
      final day = DateTime(
        seriesStart.year,
        seriesStart.month,
        seriesStart.day + i,
      );
      final key = formatLocalDateKey(day);
      dailySeries.add(
        DailyUsagePoint(
          dateKey: key,
          costSegments: Map.unmodifiable(segments[key] ?? const {}),
          costByCurrency: Map.unmodifiable(
            dailyCosts[key] ?? const <PricingCurrency, double>{},
          ),
          uncachedPromptTokens: dailyUncached[key] ?? 0,
          cachedTokens: dailyCached[key] ?? 0,
          completionTokens: dailyCompletion[key] ?? 0,
          requestCount: dailyReqs[key] ?? 0,
        ),
      );
    }

    final byFeature =
        <FeatureUsageBreakdown>[
          for (final entry in featureMap.entries)
            FeatureUsageBreakdown(
              feature: entry.key,
              promptTokens: entry.value.promptTokens,
              cachedTokens: entry.value.cachedTokens,
              completionTokens: entry.value.completionTokens,
              requestCount: entry.value.requestCount,
              share: totalTokens == 0
                  ? 0.0
                  : entry.value.totalTokens / totalTokens,
              estimatedCost: entry.value.costs.singleAmount,
              costByCurrency: Map.unmodifiable(entry.value.costs),
            ),
        ]..sort((a, b) {
          final byTok = b.totalTokens.compareTo(a.totalTokens);
          if (byTok != 0) return byTok;
          final byReq = b.requestCount.compareTo(a.requestCount);
          if (byReq != 0) return byReq;
          return a.feature.index.compareTo(b.feature.index);
        });

    final byModel =
        <ModelUsageBreakdown>[
          for (final acc in modelMap.values)
            ModelUsageBreakdown(
              provider: acc.provider,
              model: acc.model,
              promptTokens: acc.promptTokens,
              cachedTokens: acc.cachedTokens,
              completionTokens: acc.completionTokens,
              requestCount: acc.requestCount,
              share: totalTokens == 0 ? 0.0 : acc.totalTokens / totalTokens,
              estimatedCost: acc.costs.singleAmount,
              currency: acc.costs.keys.firstOrNull,
            ),
        ]..sort((a, b) {
          final byTok = b.totalTokens.compareTo(a.totalTokens);
          if (byTok != 0) return byTok;
          return a.model.compareTo(b.model);
        });

    return UsageAnalyticsSnapshot(
      range: range,
      totalTokens: totalTokens,
      promptTokens: promptTokens,
      uncachedPromptTokens: uncachedPromptTokens,
      completionTokens: completionTokens,
      cachedTokens: cachedTokens,
      requestCount: requestCount,
      avgTokensPerRequest: avgTokensPerRequest,
      unpricedRequestCount: unpriced,
      hasCachedTokenTelemetry: hasCachedTokenTelemetry,
      cacheHitRate: cacheHitRate,
      todayTokens: todayTokens,
      monthTokens: monthTokens,
      estimatedCost: costs.singleAmount,
      cacheSavingsCost: saved.singleAmount,
      projectedMonthlyCost: projected.singleAmount,
      costByCurrency: Map.unmodifiable(costs),
      todayCostByCurrency: Map.unmodifiable(dayCosts),
      monthCostByCurrency: Map.unmodifiable(monthCosts),
      cacheSavingsByCurrency: Map.unmodifiable(saved),
      projectedMonthlyCostByCurrency: Map.unmodifiable(projected),
      dailyAverageByCurrency: Map.unmodifiable(average),
      dailySeries: List<DailyUsagePoint>.unmodifiable(dailySeries),
      byFeature: List<FeatureUsageBreakdown>.unmodifiable(byFeature),
      byModel: List<ModelUsageBreakdown>.unmodifiable(byModel),
    );
  }
}

final class _UsageAccumulator {
  final costs = <PricingCurrency, double>{};
  int promptTokens = 0;
  int cachedTokens = 0;
  int completionTokens = 0;
  int requestCount = 0;

  int get totalTokens => promptTokens + completionTokens;

  void add({
    required int prompt,
    required int cached,
    required int completion,
  }) {
    promptTokens += prompt;
    cachedTokens += cached;
    completionTokens += completion;
    requestCount += 1;
  }
}

final class _ModelAccumulator extends _UsageAccumulator {
  _ModelAccumulator({required this.provider, required this.model});

  final String provider;
  final String model;
}
