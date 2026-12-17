import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/settings/settings_subpages.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Forum implements ForumAdapter {
  @override
  String get siteId => 'test';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Models implements LlmProvider {
  @override
  Future<List<String>> listModels({LlmCancelToken? cancelToken}) async => [
    'deepseek-flash',
    'deepseek-v4-pro',
    'unpriced-test-model',
  ];
  @override
  void close() {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CatalogTransport extends http.BaseClient {
  final client = http.Client();
  final hosts = <String>[];
  bool failPrimary = true;
  bool offline = false;
  bool sentAuth = false;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    hosts.add(request.url.host);
    sentAuth |= request.headers.containsKey('authorization');
    if (offline || (failPrimary && request.url.host == 'models.dev')) {
      throw http.ClientException('simulated offline');
    }
    return client.send(request);
  }

  @override
  void close() => client.close();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('manual pricing catalog through the engine, picker and usage ledger', (
    tester,
  ) async {
    const live = bool.fromEnvironment('PRICING_LIVE');
    const url = 'https://api.deepseek.com/v1';
    const model = 'deepseek-flash';
    const other = 'deepseek-v4-pro';
    const restart = bool.fromEnvironment('PRICING_RESTART');
    if (restart) {
      // Run on a disposable device. Separate the preferences and JSON from
      // the usual profile even when the test APK is installed in place.
      SharedPreferences.setPrefix('pricing_walk.');
    } else {
      SharedPreferences.setMockInitialValues({
        'llmPresetId': 'deepseek',
        'llmBaseUrl': url,
        'llmModel': model,
      });
    }
    final prefs = await SharedPreferences.getInstance();
    final phase = prefs.getInt('phase') ?? 0;
    if (restart && phase == 0) {
      await prefs.setString('llmPresetId', 'deepseek');
      await prefs.setString('llmBaseUrl', url);
      await prefs.setString('llmModel', model);
    }
    debugPrint('PRICING_PHASE $phase');
    final db = DejavuDatabase(NativeDatabase.memory());
    final dir = restart
        ? await Directory(
            '${(await getApplicationSupportDirectory()).path}/pricing_walk',
          ).create()
        : await Directory.systemTemp.createTemp('dejavu_price_walk');
    final file = File('${dir.path}/models.dev.json');
    final scheduler = RequestScheduler();
    final adapter = _Forum();
    final repo = ForumRepository(
      adapter: adapter,
      db: db,
      scheduler: scheduler,
    );
    final deps = AppDependencies(
      adapter: adapter,
      database: db,
      scheduler: scheduler,
      repository: repo,
      prefetcher: Prefetcher(repo),
      summaryStore: DriftSummaryStore(db),
      hotRadarStore: DriftHotRadarStore(db),
      dailyDigestStore: DriftDailyDigestStore(db),
      usageLedger: DriftUsageLedger(db),
      cacheEvictor: CacheEvictor(db),
      historyPruner: HistoryPruner(db),
      avatarCache: AvatarDiskCache(dir),
      prefs: prefs,
      secretStore: MemorySecretStore(),
      supportDirPath: dir.path,
    );
    final transport = _CatalogTransport()..failPrimary = phase == 0;
    final capture = GlobalKey();
    final shots = Directory(
      Platform.isAndroid
          ? '${Directory.systemTemp.path}/pricing_shots'
          : const String.fromEnvironment(
              'PRICING_OUT',
              defaultValue: '/tmp/dejavu-price-walk',
            ),
    );
    var updates = 0;
    LlmCancelToken? pending;
    Future<ModelsDevCatalog> fetch(
      LlmCancelToken token,
      ProgressCallback progress,
    ) async {
      updates++;
      if (phase == 0 && updates == 1) {
        pending = token;
        final wait = Completer<void>();
        token.addListener(wait.complete);
        await wait.future;
        throw const LlmCancelledException();
      }
      // The restart test seeds a different quote before the live refresh.
      if ((live && !(restart && phase == 0 && updates == 2)) ||
          transport.offline) {
        return ModelsDevPricingClient(client: transport).fetch(
          cancelToken: token,
          onProgress: (p) {
            debugPrint('PRICING_STAGE ${p.title}');
            progress(p);
          },
        );
      }
      return ModelsDevCatalog.fromJson(
        {
          'deepseek': {
            'models': {
              model: {
                'cost': {
                  'input': transport.failPrimary ? 1 : 2,
                  'cache_read': .2,
                  'output': 3,
                },
              },
              other: {
                'cost': {'input': 4, 'cache_read': .5, 'output': 8},
              },
            },
          },
        },
        snapshotAtMs: transport.failPrimary
            ? DateTime.now().millisecondsSinceEpoch
            : null,
      );
    }

    addTearDown(() async {
      transport.close();
      scheduler.close();
      deps.disposeImages();
      await db.close();
      if (!restart) await dir.delete(recursive: true);
    });
    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
    }

    Future<void> snap(String name) async {
      if (!const bool.fromEnvironment('PRICING_CAPTURE')) return;
      await settle();
      await shots.create(recursive: true);
      final boundary =
          capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(
        pixelRatio: Platform.isAndroid ? 2 : 1,
      );
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      await File(
        '${shots.path}/$name.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
      debugPrint('PRICING_SHOT ${shots.path}/$name.png');
    }

    Future<void> tap(Finder f) async {
      if (f.hitTestable().evaluate().isEmpty) {
        await tester.ensureVisible(f);
        await settle();
      }
      await tester.tap(f);
      await settle();
    }

    Future<void> until(bool Function() condition, String label) async {
      final sw = Stopwatch()..start();
      while (!condition()) {
        if (sw.elapsed.inSeconds > 40 ||
            find.textContaining('更新失败').evaluate().isNotEmpty) {
          await snap('error-$label');
          fail('$label failed, requests ${transport.hosts}');
        }
        await tester.pump(const Duration(milliseconds: 100));
      }
      await settle();
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: deps.secretStore,
              supportDirPath: dir.path,
            ),
          ),
          modelsDevClientProvider.overrideWithValue(fetch),
        ],
        child: RepaintBoundary(
          key: capture,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: AiEngineSettingsPage(providerBuilder: (_) => _Models()),
          ),
        ),
      ),
    );
    await settle();
    final container = ProviderScope.containerOf(
      capture.currentContext!,
      listen: false,
    );
    AppSettings settings() => container.read(appSettingsProvider);
    final update = find.text('更新价格目录');
    final input = find.byKey(const Key('usage_input_price_field'));
    Future<void> openPrices() async {
      await tap(find.text('用量与预算'));
      await tap(find.text('调整预算与单价'));
      await tester.ensureVisible(input);
      await settle();
    }

    Future<void> switchTo(String id) async {
      final field = find.byKey(const Key('settings_model'));
      await tester.ensureVisible(field);
      await tester.enterText(field, id);
      FocusManager.instance.primaryFocus?.unfocus();
      await settle();
      await tap(find.byKey(const Key('settings_save_llm')));
      await until(
        () =>
            settings().llmModel == id &&
            find.text('AI 配置已安全保存').evaluate().isNotEmpty,
        'save-model',
      );
      expect(prefs.getString('llmModel'), id);
    }

    expect(updates, 0);
    if (phase > 0) {
      final saved = await file.readAsString();
      final locked = settings().pricingFor(url, model)!;
      final stored = await container
          .read(appSettingsProvider.notifier)
          .readPriceCatalog();
      final a = stored!.match(baseUrl: url, modelId: model)!;
      final b = stored.match(baseUrl: url, modelId: other)!;
      if (phase < 3) {
        expect(locked.locked, isTrue);
        expect(locked.inputPerMillion, 7.25);
      }
      if (phase == 1) {
        expect(settings().llmModel, model);
        expect(settings().pricingFor(url, other), isNull);
        await switchTo(other);
        expect(settings().activeModelPricing, b);
        expect(settings().toBudgetConfig().priceFor(url, other), b);
        await openPrices();
        expect(
          tester.widget<TextField>(input).controller!.text,
          b.inputPerMillion.toString(),
        );
        await snap('09-offline-switch');
        expect(updates, 0);
        expect(transport.hosts, isEmpty);
        transport.offline = !live;
        await tap(update);
        await until(
          () => find.textContaining('更新失败').evaluate().isNotEmpty,
          'offline',
        );
        expect(settings().activeModelPricing, b);
        expect(settings().pricingFor(url, model), locked);
        expect(transport.hosts, ['models.dev', 'registry.npmmirror.com']);
        await snap('10-offline-failure');
      } else if (phase == 2) {
        expect(settings().llmModel, other);
        expect(settings().activeModelPricing, b);
        await switchTo(model);
        await openPrices();
        expect(settings().activeModelPricing, locked);
        expect(tester.widget<TextField>(input).controller!.text, '7.25');
        await snap('11-locked-restart');
        await tap(find.text('重置锁定'));
        await until(() => settings().activeModelPricing == a, 'reset');
        expect(
          tester.widget<TextField>(input).controller!.text,
          a.inputPerMillion.toString(),
        );
        expect(updates, 0);
        await snap('12-unlocked');
      } else {
        expect(settings().llmModel, model);
        expect(settings().activeModelPricing, a);
        expect(settings().pricingFor(url, other), b);
        await openPrices();
        expect(find.text('重置锁定'), findsNothing);
        expect(updates, 0);
        await snap('13-reopened');
      }
      expect(await file.readAsString(), saved);
      expect(transport.sentAuth, isFalse);
      expect(tester.takeException(), isNull);
      if (phase < 3) expect(await prefs.setInt('phase', phase + 1), isTrue);
      debugPrint(
        'PRICING_COLD phase=$phase model=${settings().llmModel} input=${settings().activeModelPricing?.inputPerMillion} locked=${settings().activeModelPricing?.locked} hosts=${transport.hosts}',
      );
      return;
    }
    expect(settings().catalogStamp, isNull);
    await snap('01-engine');
    expect(update, findsNothing);
    expect(find.text('联网查价'), findsNothing);
    await tap(find.byKey(const Key('settings_list_models')));
    final sheet = find.byKey(
      Key(
        Platform.isAndroid
            ? 'settings_model_mobile_sheet'
            : 'settings_model_popover',
      ),
    );
    await until(() => sheet.evaluate().isNotEmpty, 'picker');
    await snap('02-picker');
    await tap(update);
    await snap('03-pending');
    await tap(find.text('取消'));
    expect(pending!.isCancelled, isTrue);
    expect(settings().catalogStamp, isNull);
    await tap(find.descendant(of: sheet, matching: update));
    await until(() => settings().catalogStamp != null, 'fallback');
    expect(settings().catalogStamp!.snapshotAtMs, isNotNull);
    expect(settings().activeModelPricing?.source, ModelPricingSource.modelsDev);
    await snap('04-mirror');
    expect(
      find.byKey(const ValueKey('price_dot_deepseek-flash')),
      findsOneWidget,
    );
    if (live && !restart) {
      expect(transport.hosts, contains('registry.npmmirror.com'));
    }
    await tap(find.byKey(const ValueKey('price_dot_deepseek-flash')));
    await settle();
    expect(find.text('修改'), findsNothing);
    expect(settings().budgetGuardrailMode, BudgetGuardrailMode.cost);
    expect(settings().monthlyCostLimit, 15);
    await snap('05-matched');
    await openPrices();
    expect(find.text('联网查价'), findsNothing);
    await tester.enterText(input, '7.25');
    await settle();
    FocusManager.instance.primaryFocus?.unfocus();
    await settle();
    expect(settings().activeModelPricing?.locked, isTrue);
    await snap('06-locked');
    final previous = settings().modelsDevSyncedAtMs;
    transport.failPrimary = false;
    await tap(update);
    await until(() => settings().modelsDevSyncedAtMs != previous, 'primary');
    if (live) expect(settings().catalogStamp!.snapshotAtMs, isNull);
    expect(settings().activeModelPricing?.inputPerMillion, 7.25);
    await snap('07-budget');
    final saved = await file.readAsString();
    expect(saved, isNotEmpty);
    if (restart) {
      final newCatalog = await container
          .read(appSettingsProvider.notifier)
          .readPriceCatalog();
      expect(newCatalog!.match(baseUrl: url, modelId: other), isNotNull);
      expect(
        newCatalog.match(baseUrl: url, modelId: model)!.inputPerMillion,
        isNot(7.25),
      );
      expect(settings().pricingFor(url, other), isNull);
      expect(settings().activeModelPricing!.locked, isTrue);
      expect(transport.sentAuth, isFalse);
      expect(tester.takeException(), isNull);
      expect(await prefs.setInt('phase', 1), isTrue);
      debugPrint(
        'PRICING_READY ${newCatalog.entries.length} quotes hosts=${transport.hosts}',
      );
      return;
    }
    transport.offline = true;
    await tap(update);
    await tester.pumpAndSettle();
    expect(find.textContaining('更新失败'), findsOneWidget);
    expect(await file.readAsString(), saved);
    expect(prefs.containsKey('modelsDevCatalogCache'), isFalse);
    await snap('08-offline');
    debugPrint(
      'PRICING_RESULT ${transport.hosts} ${(await container.read(appSettingsProvider.notifier).readPriceCatalog())!.entries.length} quotes',
    );
    expect(transport.sentAuth, isFalse);
    expect(tester.takeException(), isNull);
  });
}
