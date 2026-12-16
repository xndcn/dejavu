import 'dart:async';
import 'dart:convert';
import 'package:ai_core/ai_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

class _Ledger implements UsageLedger {
  final rows = <UsageRecord>[];
  @override
  Future<void> record(UsageRecord entry) async => rows.add(entry);
  @override
  Future<List<UsageRecord>> exportRecords({
    DateTime? fromInclusive,
    DateTime? toExclusive,
  }) async => rows;
  @override
  Future<UsageTotals> sumRange(
    DateTime fromInclusive,
    DateTime toExclusive,
  ) async => UsageTotals(
    promptTokens: rows.fold(0, (n, r) => n + r.promptTokens),
    completionTokens: 0,
  );
  @override
  Future<double> calibrationFactor(String provider, String model) async => 1;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const price = ModelPricing(
    currency: PricingCurrency.cny,
    inputPerMillion: 2,
    cacheReadPerMillion: .2,
    outputPerMillion: 3,
    source: ModelPricingSource.manual,
    locked: true,
  );
  test('native currency, cache read only, JSON, safe normalized identity', () {
    expect(price.calculateCost(1000000, 500000, 1000000), closeTo(4.1, 1e-10));
    expect(price.calculateCost(1000000, 2000000, 0), .2);
    expect(price.calculateCacheSavings(500000), .9);
    expect(price.currency.formatAmount(2.04), '¥2.04');
    expect(price.currency.formatAmount(.0023), '¥0.0023');
    expect(PricingCurrency.usd.formatAmount(1), r'$1.00');
    expect(ModelPricing.fromJson(price.toJson()).toJson(), price.toJson());
    expect(
      modelPricingKey('HTTPS://api.test/v1/?key=abc', ' M '),
      'https://api.test/v1|m',
    );
    for (final e in [
      'localhost',
      'http://127.0.0.1:4321/v1',
      'http://[::1]/v1',
      '::1',
      'ollama',
    ]) {
      expect(isLocalFreeEndpoint(e), isTrue, reason: e);
    }
    expect(isLocalFreeEndpoint('https://localhost.test'), isFalse);
    expect(isLocalFreeEndpoint('http://example', providerId: 'ollama'), isTrue);
  });
  test('model list parses a single raw GET with optional metadata', () async {
    var count = 0;
    final p = OpenAiCompatibleProvider(
      apiKey: 'k',
      baseUrl: 'https://router.test/v1/',
      model: 'm',
      clientFactory: () => MockClient((r) async {
        count++;
        expect(r.url.path, '/v1/models');
        expect(r.headers['Authorization'], 'Bearer k');
        return http.Response(
          jsonEncode({
            'data': [
              {
                'id': 'm',
                'context_length': 65536,
                'pricing': {
                  'prompt': '0.000003',
                  'input_cache_read': 0.0000004,
                  'completion': '0.000015',
                },
              },
              {
                'id': 'unknown',
                'pricing': {'prompt': '-1', 'completion': 'NaN'},
              },
            ],
          }),
          200,
        );
      }),
    );
    addTearDown(p.close);
    final items = await p.listModelsWithMetadata(cancelToken: LlmCancelToken());
    expect(count, 1);
    final price = items.first.pricing!;
    expect(items.first.contextWindow, 65536);
    expect(price.currency, PricingCurrency.usd);
    expect(price.inputPerMillion, 3);
    expect(price.cacheRate, closeTo(.4, 1e-8));
    expect(price.outputPerMillion, 15);
    expect(items.last.pricing, isNull);
    expect(await p.listModels(), ['m', 'unknown']);
  });
  test(
    'catalog hand pull, compact cache, dates, prefix, aliases and ambiguity',
    () async {
      var calls = 0;
      final client = ModelsDevPricingClient(
        client: MockClient((r) async {
          calls++;
          expect(r.url.toString(), 'https://models.dev/api.json');
          return http.Response(
            jsonEncode({
              'vendor': {
                'api': 'https://llm.test/v1',
                'models': {
                  'a-2.5': {
                    'name': 'unused',
                    'cost': {'input': 2, 'cache_read': .1, 'output': 6},
                    'limit': {'context': 32768},
                  },
                  'bad': {
                    'cost': {'input': 1},
                  },
                },
              },
              'other': {
                'models': {
                  'a-2.5': {
                    'cost': {'input': 3, 'output': 5},
                  },
                },
              },
            }),
            200,
          );
        }),
      );
      expect(calls, 0);
      final catalog = await client.fetch(cancelToken: LlmCancelToken());
      expect(calls, 1);
      final raw = jsonEncode(catalog.toCache());
      expect(raw, isNot(contains('unused')));
      final cached = ModelsDevCatalog.fromCache(
        jsonDecode(raw) as Map<String, dynamic>,
        catalog.syncedAtMs,
      );
      expect(cached.entries.length, 2);
      for (final id in [
        'a-2.5',
        'A-2.5-2026-01-05',
        'vendor/a-2.5',
        'a_2_5-latest',
      ]) {
        final item = cached.match(baseUrl: 'https://llm.test/v1', modelId: id)!;
        expect(item.contextWindow, 32768);
        expect(item.cacheRate, .1);
        expect(item.inputPerMillion, 2);
      }
      expect(cached.match(modelId: 'a-2.5'), isNull);
      expect(cached.match(providerId: 'other', modelId: 'a-2.5')!.cacheRate, 3);
      expect(cached.match(modelId: 'vendor/a-2.5')!.outputPerMillion, 6);
      expect(cached.match(providerId: 'vendor', modelId: 'bad'), isNull);
      await expectLater(
        ModelsDevPricingClient(
          client: MockClient((_) async => http.Response('{}', 200)),
        ).fetch(),
        throwsA(isA<LlmOtherException>()),
      );
    },
  );
  test(
    'stalled metadata and catalog cancel even if injected client ignores close',
    () async {
      http.Client client() =>
          MockClient((_) => Completer<http.Response>().future);
      final p = OpenAiCompatibleProvider(
        apiKey: '',
        baseUrl: 'https://api.test/v1',
        model: 'm',
        clientFactory: client,
      );
      addTearDown(p.close);
      final t = LlmCancelToken();
      final jobs = [
        expectLater(
          p.listModelsWithMetadata(cancelToken: t),
          throwsA(isA<LlmCancelledException>()),
        ),
        expectLater(
          ModelsDevPricingClient(client: client()).fetch(cancelToken: t),
          throwsA(isA<LlmCancelledException>()),
        ),
      ];
      t.cancel();
      await Future.wait(jobs).timeout(const Duration(seconds: 1));
    },
  );
  test(
    'same currency calendar limits include pending agent work, skip free/unknown and isolate tokens',
    () async {
      final ledger = _Ledger();
      final now = DateTime(2026, 12, 2, 10);
      for (final (id, ts, n) in [
        ('m', now, 1000000),
        ('m', DateTime(2026, 12, 1), 500000),
        ('unknown', now, 1000000),
        ('m', DateTime(2026, 11, 30), 1000000),
      ]) {
        await ledger.record(
          UsageRecord(
            timestamp: ts,
            provider: 'vendor',
            model: id,
            feature: AiFeature.imageReading,
            estimatedPromptTokens: n,
            promptTokens: n,
            completionTokens: 0,
            estimatedCost: 200,
          ),
        );
      }
      AiBudgetConfig config(ModelPricing? active, {double day = 2.03}) =>
          AiBudgetConfig(
            guardrailMode: BudgetGuardrailMode.cost,
            dailyTokenLimit: 1,
            dailyCostLimit: day,
            monthlyCostLimit: 3,
            activeModelPricing: active,
            pricingByModel: const {'vendor|m': price},
          );
      for (final active in [null, ModelPricing.localFree]) {
        await AiBudgetGuardrailChecker(ledger, config(active)).check(now);
      }
      await expectLater(
        AiBudgetGuardrailChecker(ledger, config(price)).check(
          now,
          accumulated: const LlmUsage(promptTokens: 20000, completionTokens: 0),
        ),
        throwsA(
          isA<LlmBudgetExceededException>().having(
            (e) => e.message,
            'message',
            '今日 AI 费用已达上限（¥2.04 / ¥2.03）',
          ),
        ),
      );
      await expectLater(
        AiBudgetGuardrailChecker(ledger, config(price)).check(now),
        throwsA(predicate<Object>((e) => e.toString().contains('本月 AI 费用'))),
      );
      await expectLater(
        AiBudgetGuardrailChecker(
          ledger,
          const AiBudgetConfig(dailyTokenLimit: 1),
        ).check(now),
        throwsA(predicate<Object>((e) => e.toString().contains('今日 Token'))),
      );
    },
  );
  test(
    'legacy accepted prices retain their locked native rates and origin',
    () {
      final saved = ModelPricing.fromJson({
        'currency': 'CNY',
        'input': 2,
        'cacheRead': .2,
        'output': 3,
        'source': 'aiVerified',
        'locked': true,
        'sourceUrl': 'https://vendor.test/rates',
      });
      expect(saved.locked, isTrue);
      expect(saved.currency, PricingCurrency.cny);
      expect(
        saved.calculateCost(1000000, 500000, 1000000),
        closeTo(4.1, 1e-10),
      );
      expect(saved.toJson()['sourceUrl'], 'https://vendor.test/rates');
      expect(ModelPricing.fromJson(saved.toJson()), saved);
    },
  );
}
