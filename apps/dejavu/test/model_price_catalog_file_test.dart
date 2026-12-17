import 'dart:convert';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/model_price_catalog_file.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _url = 'https://api.openai.com/v1';
const _native = ModelPricing(
  currency: PricingCurrency.usd,
  inputPerMillion: 7,
  outputPerMillion: 10,
  source: ModelPricingSource.endpointNative,
);
const _locked = ModelPricing(
  currency: PricingCurrency.cny,
  inputPerMillion: 99,
  outputPerMillion: 200,
  source: ModelPricingSource.manual,
);

ModelsDevCatalog _catalog(int value, {bool omitB = false}) =>
    ModelsDevCatalog.fromJson(
      {
        'openai': {
          'api': _url,
          'models': {
            for (final id in ['a', if (!omitB) 'test-b', 'c', 'd', 'unused'])
              id: {
                'cost': {'input': value, 'output': 8, 'cache_read': .25},
                'limit': {'context': 64000},
              },
          },
        },
      },
      syncedAtMs: 100 + value,
      snapshotAtMs: 90 + value,
    );

Future<bool> _choose(
  AppSettingsController ctrl,
  String model, {
  String url = _url,
}) => ctrl.saveLlmConfig(
  aiEnabled: true,
  threadSummaryEnabled: true,
  presetId: 'openai',
  baseUrl: url,
  model: model,
  contextWindow: 64000,
  maxOutputTokens: 3200,
  dailyTokenLimit: 300000,
  monthlyTokenLimit: 5000000,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late SharedPreferences prefs;
  late ModelPriceCatalogFile file;
  late ProviderContainer container;
  AppSettingsController controller() =>
      container.read(appSettingsProvider.notifier);
  AppSettings settings() => container.read(appSettingsProvider);
  ProviderContainer start() => ProviderContainer(
    overrides: [
      appSettingsProvider.overrideWith(
        () => AppSettingsController(
          prefs: prefs,
          initialSecretStore: MemorySecretStore(),
          supportDirPath: dir.path,
        ),
      ),
    ],
  );
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('dejavu-pricing-');
    file = ModelPriceCatalogFile(dir.path);
    SharedPreferences.setMockInitialValues({
      'llmBaseUrl': _url,
      'llmModel': 'a',
    });
    prefs = await SharedPreferences.getInstance();
    container = start();
    addTearDown(() async {
      container.dispose();
      await dir.delete(recursive: true);
    });
  });

  test(
    'offline switch saves one quote, ledger and AI ignore the file after restart',
    () async {
      await controller().saveCatalog(_catalog(3));
      final json =
          jsonDecode(await file.file.readAsString()) as Map<String, dynamic>;
      expect(json['entries'], hasLength(5));
      expect(json['snapshotAtMs'], 93);
      expect(settings().modelPricingOverrides.keys, [
        modelPricingKey(_url, 'a'),
      ]);
      expect(settings().pricingFor(_url, 'test_b'), isNull);
      expect(settings().toBudgetConfig().priceFor(_url, 'unused'), isNull);
      expect(
        prefs.getString('modelPricingOverrides'),
        isNot(contains('unused')),
      );
      expect(prefs.containsKey('modelsDevCatalogCache'), isFalse);
      container.dispose();
      container = start();
      expect(await _choose(controller(), 'test_b'), isTrue);
      final b = settings().activeModelPricing!;
      expect(b.inputPerMillion, 3);
      expect(b.cacheReadPerMillion, .25);
      expect(b.contextWindow, 64000);
      expect(b.source, ModelPricingSource.modelsDev);
      expect(b.locked, isFalse);

      // Different on-disk prices must not affect the budget or history until
      // the user applies an update. A new selection can use the offline file.
      await file.file.writeAsString(jsonEncode(_catalog(6).toCache()));
      container.dispose();
      container = start();
      final budget = settings().toBudgetConfig();
      expect(budget.activeModelPricing, b);
      expect(budget.priceFor('openai', 'a')!.inputPerMillion, 3);
      expect(budget.priceFor(_url, 'c'), isNull);
      expect(
        budget
            .charge(
              UsageRecord(
                timestamp: DateTime.utc(2026),
                provider: _url,
                model: 'test_b',
                feature: AiFeature.threadQa,
                estimatedPromptTokens: 1,
                promptTokens: 1000000,
                completionTokens: 0,
              ),
            )!
            .amount,
        3,
      );
      await _choose(controller(), 'c');
      expect(settings().activeModelPricing!.inputPerMillion, 6);
      await file.file.delete();
      await _choose(controller(), 'a');
      expect(settings().activeModelPricing!.inputPerMillion, 3);
      await _choose(controller(), 'unknown');
      expect(settings().activeModelPricing, isNull);
    },
  );

  test(
    'refresh updates stored directory quotes, honors native and manual prices and reset',
    () async {
      final ctrl = controller();
      await ctrl.saveCatalog(_catalog(1));
      await _choose(ctrl, 'test_b');
      await ctrl.saveEndpointPrices(_url, {'c': _native, 'd': _native});
      await ctrl.setModelPricing(_url, 'd', _locked);
      await ctrl.setModelPricing(_url, 'a', _locked);
      await ctrl.saveCatalog(_catalog(2));
      expect(settings().activeModelPricing!.inputPerMillion, 2);
      expect(settings().pricingFor(_url, 'c'), _native);
      expect(settings().pricingFor(_url, 'a')!.locked, isTrue);
      expect(settings().pricingFor(_url, 'd')!.inputPerMillion, 99);
      await ctrl.setModelPricing(_url, 'a', null);
      await ctrl.setModelPricing(_url, 'd', null);
      expect(settings().pricingFor(_url, 'a')!.inputPerMillion, 2);
      expect(settings().pricingFor(_url, 'd'), _native);
      await ctrl.saveCatalog(_catalog(4, omitB: true));
      expect(settings().pricingFor(_url, 'a')!.inputPerMillion, 4);
      expect(settings().activeModelPricing!.inputPerMillion, 2);
      await _choose(ctrl, 'unused', url: 'http://127.0.0.1:9999');
      expect(settings().activeModelPricing, ModelPricing.localFree);
      expect(settings().modelPricingOverrides, hasLength(4));
    },
  );

  test(
    'queued refresh, model switch and lock finish in order even after cancellation',
    () async {
      final ctrl = controller();
      await ctrl.saveCatalog(_catalog(1));
      final prior = await file.file.readAsString();
      final token = LlmCancelToken();
      final cancel = ctrl.saveCatalog(_catalog(2), cancelToken: token);
      token.cancel();
      await expectLater(cancel, throwsA(isA<LlmCancelledException>()));
      expect(await file.file.readAsString(), prior);
      expect(settings().activeModelPricing!.inputPerMillion, 1);
      final update = ctrl.saveCatalog(_catalog(3));
      final select = _choose(ctrl, 'test_b');
      final lock = ctrl.setModelPricing(_url, 'test_b', _locked);
      await update;
      await select;
      await lock;
      expect(settings().activeModelPricing!.inputPerMillion, 99);
      expect(settings().pricingFor(_url, 'a')!.inputPerMillion, 3);
      expect((await file.read())!.syncedAtMs, 103);
    },
  );

  test(
    'abort before rename, invalid JSON and failed replacement keep saved quotes',
    () async {
      final ctrl = controller();
      await ctrl.saveCatalog(_catalog(2));
      final prior = await file.file.readAsString();
      final token = LlmCancelToken();
      await expectLater(
        file.replace(
          _catalog(3),
          cancelToken: token,
          beforeCommit: (_) async => token.cancel(),
        ),
        throwsA(isA<LlmCancelledException>()),
      );
      expect(await file.file.readAsString(), prior);
      expect(dir.listSync(), hasLength(1));
      await file.file.writeAsString('{');
      expect(await file.read(), isNull);
      await _choose(ctrl, 'c');
      expect(settings().activeModelPricing, isNull);
      await _choose(ctrl, 'a');
      await file.file.delete();
      final blocker = await Directory(file.file.path).create();
      await expectLater(
        ctrl.saveCatalog(_catalog(5)),
        throwsA(isA<LlmOtherException>()),
      );
      expect(settings().activeModelPricing!.inputPerMillion, 2);
      container.dispose();
      container = start();
      expect(settings().activeModelPricing!.inputPerMillion, 2);
      expect(settings().modelsDevSyncedAtMs, 102);
      await blocker.delete();
      await controller().saveCatalog(_catalog(6));
      expect(settings().activeModelPricing!.inputPerMillion, 6);
    },
  );
}
