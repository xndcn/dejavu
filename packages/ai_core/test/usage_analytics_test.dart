import 'package:ai_core/ai_core.dart';
import 'package:test/test.dart';

class _InMemoryUsageLedger implements UsageLedger {
  _InMemoryUsageLedger(this.records);

  final List<UsageRecord> records;

  @override
  Future<double> calibrationFactor(String provider, String model) async => 1.0;

  @override
  Future<List<UsageRecord>> exportRecords({
    DateTime? fromInclusive,
    DateTime? toExclusive,
  }) async {
    return records.where((r) {
      final ts = r.timestamp.toUtc();
      if (fromInclusive != null && ts.isBefore(fromInclusive.toUtc())) {
        return false;
      }
      if (toExclusive != null && !ts.isBefore(toExclusive.toUtc())) {
        return false;
      }
      return true;
    }).toList();
  }

  @override
  Future<void> record(UsageRecord entry) async => records.add(entry);

  @override
  Future<Map<AiFeature, UsageTotals>> sumByFeature(
    DateTime fromInclusive,
    DateTime toExclusive,
  ) async => const <AiFeature, UsageTotals>{};

  @override
  Future<UsageTotals> sumRange(
    DateTime fromInclusive,
    DateTime toExclusive,
  ) async => UsageTotals.zero;
}

void main() {
  test(
    'independent native buckets, same name on two gateways and USD fallback',
    () {
      const now = '2026-11-11T12:00:00';
      UsageRecord row(String vendor, {double? estimate}) => UsageRecord(
        timestamp: DateTime.parse(now),
        provider: vendor,
        model: 'm',
        feature: AiFeature.threadSummary,
        estimatedPromptTokens: 1000000,
        promptTokens: 1000000,
        cachedTokens: 500000,
        completionTokens: 500000,
        estimatedCost: estimate,
      );
      const config = AiBudgetConfig(
        pricingByModel: {
          'a|m': ModelPricing(
            currency: PricingCurrency.cny,
            inputPerMillion: 2,
            cacheReadPerMillion: .2,
            outputPerMillion: 3,
            source: ModelPricingSource.manual,
          ),
          'b|m': ModelPricing(
            currency: PricingCurrency.usd,
            inputPerMillion: 4,
            outputPerMillion: 8,
            source: ModelPricingSource.modelsDev,
          ),
        },
        inputPricePerMillion: 1,
        outputPricePerMillion: 6,
      );
      final snap = const UsageAnalyticsAggregator().aggregate(
        [
          row('A', estimate: 200),
          row('b'),
          row('legacy', estimate: 1),
          row('fallback'),
        ],
        range: UsageTimeRange.today,
        budget: config,
        now: DateTime.parse(now),
      );
      expect(snap.estimatedCost, isNull);
      expect(snap.cacheSavingsCost, isNull);
      expect(snap.costByCurrency, {
        PricingCurrency.usd: 13,
        PricingCurrency.cny: 2.6,
      });
      expect(snap.todayCostByCurrency, snap.costByCurrency);
      expect(snap.monthCostByCurrency, snap.costByCurrency);
      expect(snap.dailySeries.last.costByCurrency, snap.costByCurrency);
      expect(snap.byFeature.first.costByCurrency, snap.costByCurrency);
      expect(
        snap.byModel.singleWhere((m) => m.provider == 'A').currency,
        PricingCurrency.cny,
      );
      expect(
        snap.byModel.singleWhere((m) => m.provider == 'b').estimatedCost,
        8,
      );
      expect(snap.projectedMonthlyCostByCurrency[PricingCurrency.usd], 390);
      expect(snap.cacheSavingsByCurrency, {
        PricingCurrency.cny: .9,
        PricingCurrency.usd: 0,
      });
      expect(
        snap.costByCurrency.formatted(preferred: PricingCurrency.cny),
        r'¥2.60 + $13.00',
      );
    },
  );
  test('history wins, otherwise 45/35/20, no inverse for free models', () {
    const price = ModelPricing(
      currency: PricingCurrency.usd,
      inputPerMillion: 4,
      cacheReadPerMillion: 1,
      outputPerMillion: 10,
      source: ModelPricingSource.modelsDev,
    );
    final rate = BudgetTranslationHelper(price);
    expect(rate.costForTokens(1000000), closeTo(4.15, 1e-8));
    expect(rate.tokensForCost(4.15), 1000000);
    final real = BudgetTranslationHelper(
      price,
      promptTokens: 900,
      cachedTokens: 500,
      completionTokens: 100,
    );
    expect(real.costForTokens(1000000), closeTo(3.1, 1e-8));
    expect(real.tokensForCost(3.1), 1000000);
    expect(real.summariesForTokens(48000), 2);
    expect(
      BudgetTranslationHelper(ModelPricing.localFree).tokensForCost(1),
      isNull,
    );
  });

  group('UsageAnalyticsAggregator', () {
    const aggregator = UsageAnalyticsAggregator();
    final now = DateTime(2026, 12, 10, 15, 30);

    test('handles empty records gracefully without NaN or pricing crash', () {
      final snap = aggregator.aggregate(
        const <UsageRecord>[],
        range: UsageTimeRange.thisMonth,
        budget: const AiBudgetConfig(),
        now: now,
      );

      expect(snap.totalTokens, 0);
      expect(snap.requestCount, 0);
      expect(snap.avgTokensPerRequest, 0.0);
      expect(snap.cacheHitRate, 0.0);
      expect(snap.hasCachedTokenTelemetry, isFalse);
      expect(snap.estimatedCost, isNull);
      expect(snap.cacheSavingsCost, isNull);
      expect(snap.projectedMonthlyCost, isNull);
      expect(snap.dailySeries, hasLength(14));
      expect(snap.dailySeries.first.dateKey, '2026-11-27');
      expect(snap.dailySeries.last.dateKey, '2026-12-10');
      expect(snap.byModel, isEmpty);
      expect(snap.byFeature, hasLength(AiFeature.values.length));
      expect(
        snap.byFeature.every((f) => f.isZero && f.hiddenByDefault),
        isTrue,
      );
    });

    test(
      'aggregates across today, last 7 days, this month, and cross-month 14-day series with cache savings & multi-model grouping',
      () async {
        final records = <UsageRecord>[
          // Previous month, inside 14-day series (Nov 29) -> visible in 14d series only, excluded from thisMonth & last7
          UsageRecord(
            timestamp: DateTime(2026, 11, 29, 10, 0).toUtc(),
            provider: 'openai',
            model: 'gpt-4o-mini',
            feature: AiFeature.dailyDigest,
            estimatedPromptTokens: 450,
            promptTokens: 500,
            completionTokens: 200,
            cachedTokens: 100,
          ),
          // Dec 2 -> inside thisMonth & 14d series, outside last7 (Dec 4..10)
          UsageRecord(
            timestamp: DateTime(2026, 12, 2, 9, 0).toUtc(),
            provider: 'deepseek',
            model: 'deepseek-chat',
            feature: AiFeature.topicBroadsheet,
            estimatedPromptTokens: 900,
            promptTokens: 1000,
            completionTokens: 500,
            cachedTokens: 0,
          ),
          // Dec 6 -> inside last7, thisMonth, 14d series
          UsageRecord(
            timestamp: DateTime(2026, 12, 6, 14, 0).toUtc(),
            provider: 'openai',
            model: 'gpt-6.1-terra',
            feature: AiFeature.threadQa,
            estimatedPromptTokens: 1900,
            promptTokens: 2000,
            completionTokens: 1000,
            cachedTokens: 1000,
          ),
          // Dec 10 (today) -> inside today, last7, thisMonth, 14d series
          UsageRecord(
            timestamp: DateTime(2026, 12, 10, 8, 30).toUtc(),
            provider: 'openai',
            model: 'gpt-6.1-terra',
            feature: AiFeature.threadSummary,
            estimatedPromptTokens: 3800,
            promptTokens: 4000,
            completionTokens: 1000,
            cachedTokens: 2000,
          ),
          // Debug probe today -> flagged hiddenByDefault even when non-zero
          UsageRecord(
            timestamp: DateTime(2026, 12, 10, 11, 0).toUtc(),
            provider: '',
            model: '',
            feature: AiFeature.debugProbe,
            estimatedPromptTokens: 100,
            promptTokens: 100,
            completionTokens: 50,
            cachedTokens: 999, // clamped to promptTokens
          ),
          // Future timestamp -> ignored
          UsageRecord(
            timestamp: DateTime(2026, 12, 12, 10, 0).toUtc(),
            provider: 'openai',
            model: 'gpt-6.1-terra',
            feature: AiFeature.threadSummary,
            estimatedPromptTokens: 9999,
            promptTokens: 9999,
            completionTokens: 9999,
          ),
        ];

        const pricedBudget = AiBudgetConfig(
          inputPricePerMillion: 2.0,
          outputPricePerMillion: 8.0,
        );
        final ledger = _InMemoryUsageLedger(records);

        // 1. This month (Dec 1..10)
        final monthSnap = await aggregator.loadFromLedger(
          ledger,
          range: UsageTimeRange.thisMonth,
          budget: pricedBudget,
          now: now,
        );
        expect(monthSnap.requestCount, 4);
        expect(monthSnap.promptTokens, 7100);
        expect(monthSnap.completionTokens, 2550);
        expect(monthSnap.totalTokens, 9650);
        expect(monthSnap.cachedTokens, 3100); // 0 + 1000 + 2000 + clamped 100
        expect(monthSnap.uncachedPromptTokens, 4000);
        expect(monthSnap.hasCachedTokenTelemetry, isTrue);
        expect(monthSnap.cacheHitRate, closeTo(3100 / 7100, 1e-6));
        expect(monthSnap.avgTokensPerRequest, closeTo(9650 / 4, 1e-6));
        expect(monthSnap.todayTokens, 5150);
        expect(monthSnap.monthTokens, 9650);

        // Cost = (7100 * 2 + 2550 * 8) / 1e6 = (14200 + 20400) / 1e6 = 0.0346
        expect(monthSnap.estimatedCost, closeTo(0.0346, 1e-6));
        // No cache price means full input price.
        expect(monthSnap.cacheSavingsCost, 0);
        // Projected monthly = 0.0346 / 10 * 31
        expect(monthSnap.projectedMonthlyCost, closeTo(0.0346 / 10 * 31, 1e-6));

        // 14-day series includes Nov 29 even when range is thisMonth
        expect(monthSnap.dailySeries, hasLength(14));
        final nov29 = monthSnap.dailySeries.singleWhere(
          (d) => d.dateKey == '2026-11-29',
        );
        expect(nov29.uncachedPromptTokens, 400);
        expect(nov29.cachedTokens, 100);
        expect(nov29.completionTokens, 200);
        expect(nov29.promptTokens, 500);
        expect(nov29.totalTokens, 700);
        expect(nov29.requestCount, 1);

        // Feature sorting descending by totalTokens + debugProbe hiddenByDefault
        expect(monthSnap.byFeature.first.feature, AiFeature.threadSummary);
        expect(monthSnap.byFeature.first.totalTokens, 5000);
        expect(monthSnap.byFeature.first.hiddenByDefault, isFalse);
        final debugItem = monthSnap.byFeature.singleWhere(
          (f) => f.feature == AiFeature.debugProbe,
        );
        expect(debugItem.isDebugFeature, isTrue);
        expect(debugItem.hiddenByDefault, isTrue);
        expect(debugItem.isZero, isFalse);

        // Model grouping sorted descending by totalTokens
        expect(monthSnap.byModel, hasLength(3));
        expect(monthSnap.byModel.first.provider, 'openai');
        expect(monthSnap.byModel.first.model, 'gpt-6.1-terra');
        expect(monthSnap.byModel.first.requestCount, 2);
        expect(monthSnap.byModel.first.totalTokens, 8000);
        expect(monthSnap.byModel.last.provider, 'custom');
        expect(monthSnap.byModel.last.model, 'unknown');

        // 2. Last 7 days (Dec 4..10) excludes Dec 2 deepseek record
        final last7Snap = await aggregator.loadFromLedger(
          ledger,
          range: UsageTimeRange.last7Days,
          budget: pricedBudget,
          now: now,
        );
        expect(last7Snap.requestCount, 3);
        expect(last7Snap.totalTokens, 8150);
        expect(last7Snap.byModel, hasLength(2));

        // 3. Today (Dec 10)
        final todaySnap = await aggregator.loadFromLedger(
          ledger,
          range: UsageTimeRange.today,
          budget: const AiBudgetConfig(), // no pricing
          now: now,
        );
        expect(todaySnap.requestCount, 2);
        expect(todaySnap.totalTokens, 5150);
        expect(todaySnap.estimatedCost, isNull);
        expect(todaySnap.cacheSavingsCost, isNull);
        expect(todaySnap.projectedMonthlyCost, isNull);
        expect(todaySnap.byFeature.first.estimatedCost, isNull);
      },
    );
  });
}
