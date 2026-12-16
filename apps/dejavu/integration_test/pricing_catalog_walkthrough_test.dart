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
  testWidgets(
    'manual pricing catalog through the engine, picker and usage ledger',
    (tester) async {
      const live = bool.fromEnvironment('PRICING_LIVE');
      const url = 'https://api.deepseek.com/v1';
      const model = 'deepseek-flash';
      SharedPreferences.setMockInitialValues({
        'llmPresetId': 'deepseek',
        'llmBaseUrl': url,
        'llmModel': model,
      });
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final dir = await Directory.systemTemp.createTemp('dejavu_price_walk');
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
      final transport = _CatalogTransport();
      final capture = GlobalKey();
      final shots = Directory(
        Platform.isAndroid
            ? '/sdcard/Download/dejavu_price_${DateTime.now().millisecondsSinceEpoch}'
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
        if (updates == 1) {
          pending = token;
          final wait = Completer<void>();
          token.addListener(wait.complete);
          await wait.future;
          throw const LlmCancelledException();
        }
        if (live || transport.offline) {
          return ModelsDevPricingClient(client: transport).fetch(
            cancelToken: token,
            onProgress: (p) {
              debugPrint('PRICING_STAGE ${p.title}');
              progress(p);
            },
          );
        }
        return ModelsDevCatalog.fromJson({
          'deepseek': {
            'models': {
              model: {
                'cost': {'input': 1, 'cache_read': .2, 'output': 3},
              },
            },
          },
        }, snapshotAtMs: DateTime.now().millisecondsSinceEpoch);
      }

      addTearDown(() async {
        transport.close();
        scheduler.close();
        deps.disposeImages();
        await db.close();
        await dir.delete(recursive: true);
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
            capture.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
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
      expect(updates, 0);
      expect(settings().modelsDevCatalogCache, isNull);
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
      expect(settings().modelsDevCatalogCache, isNull);
      await tap(find.descendant(of: sheet, matching: update));
      await until(() => settings().modelsDevCatalogCache != null, 'fallback');
      expect(settings().modelsDevCatalogCache!.snapshotAtMs, isNotNull);
      expect(
        settings().activeModelPricing?.source,
        ModelPricingSource.modelsDev,
      );
      await snap('04-mirror');
      expect(
        find.byKey(const ValueKey('price_dot_deepseek-flash')),
        findsOneWidget,
      );
      if (live) expect(transport.hosts, contains('registry.npmmirror.com'));
      await tap(find.byKey(const ValueKey('price_dot_deepseek-flash')));
      await settle();
      expect(find.text('修改'), findsNothing);
      expect(settings().budgetGuardrailMode, BudgetGuardrailMode.cost);
      expect(settings().monthlyCostLimit, 15);
      await snap('05-matched');
      await tap(find.text('用量与预算'));
      await tap(find.text('调整预算与单价'));
      expect(find.text('联网查价'), findsNothing);
      final input = find.byKey(const Key('usage_input_price_field'));
      await tester.ensureVisible(input);
      await settle();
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
      if (live) expect(settings().modelsDevCatalogCache!.snapshotAtMs, isNull);
      expect(settings().activeModelPricing?.inputPerMillion, 7.25);
      await snap('07-budget');
      final saved = prefs.getString('modelsDevCatalogCache');
      expect(saved, isNotEmpty);
      transport.offline = true;
      await tap(update);
      await tester.pumpAndSettle();
      expect(find.textContaining('更新失败'), findsOneWidget);
      expect(prefs.getString('modelsDevCatalogCache'), saved);
      await snap('08-offline');
      debugPrint(
        'PRICING_RESULT ${transport.hosts} ${settings().modelsDevCatalogCache!.entries.length} quotes',
      );
      expect(transport.sentAuth, isFalse);
      expect(tester.takeException(), isNull);
    },
  );
}
