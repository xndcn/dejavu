import 'dart:async';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/settings/model_autocomplete_field.dart';
import 'package:dejavu/features/settings/settings_subpages.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ConfigurableStubLlm implements LlmProvider {
  _ConfigurableStubLlm({required this.onListModels});

  @override
  String get id => 'stub';
  final Future<List<String>> Function(LlmCancelToken? cancelToken) onListModels;

  @override
  Future<List<String>> listModels({LlmCancelToken? cancelToken}) =>
      onListModels(cancelToken);

  @override
  Future<LlmResponse> chat(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) => throw UnimplementedError();

  @override
  Stream<LlmChunk> stream(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) => const Stream<LlmChunk>.empty();

  @override
  Future<Duration> testConnection({LlmCancelToken? cancelToken}) async =>
      const Duration(milliseconds: 50);

  @override
  void close() {}
}

class _MinimalForumAdapter implements ForumAdapter {
  @override
  String get siteId => '4d4y';
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => const <ForumCapability>{};
  @override
  Stream<SessionState> get sessionChanges => const Stream<SessionState>.empty();
  @override
  Future<Session> login(LoginRequest request) => throw UnimplementedError();
  @override
  Future<Session?> restoreSession() async => null;
  @override
  Future<void> logout() async {}
  @override
  Future<List<Board>> fetchBoards() async => const <Board>[];
  @override
  Future<ThreadListPage> fetchThreadList(
    String boardId, {
    int page = 1,
    ThreadListMode mode = ThreadListMode.latest,
    ThreadListTimeQuery? timeQuery,
    ForumCancellation? cancellation,
    TransferProgressCallback? onProgress,
  }) async => ThreadListPage(
    boardId: boardId,
    page: page,
    totalPages: 1,
    threads: const <ThreadSummary>[],
  );
  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async => throw UnimplementedError();
  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<void> close() async {}
}

Future<ProviderContainer> _createTestContainer({
  Future<ModelsDevCatalog> Function(LlmCancelToken, ProgressCallback)? fetch,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final prefs = await SharedPreferences.getInstance();
  final db = DejavuDatabase(NativeDatabase.memory());
  final tmp = Directory.systemTemp.createTempSync('dejavu_model_ac_test_');
  final adapter = _MinimalForumAdapter();
  final scheduler = RequestScheduler(
    minSpacing: Duration.zero,
    maxSpacing: Duration.zero,
  );
  final repo = ForumRepository(
    adapter: adapter,
    db: db,
    scheduler: scheduler,
    reparser: const DiscuzIsolateReparser(useIsolate: false),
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
    avatarCache: AvatarDiskCache(tmp),
    prefs: prefs,
    secretStore: MemorySecretStore(),
    supportDirPath: tmp.path,
  );
  addTearDown(() async {
    scheduler.close();
    await db.close();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });
  final container = ProviderContainer(
    overrides: [
      if (fetch != null) modelsDevClientProvider.overrideWithValue(fetch),
      appDependenciesProvider.overrideWithValue(deps),
      appSettingsProvider.overrideWith(
        () => AppSettingsController(
          prefs: prefs,
          initialSecretStore: deps.secretStore,
          supportDirPath: deps.supportDirPath,
        ),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  testWidgets(
    'manual catalog lights up only quoted rows and shows native / locked source dots',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var count = 0;
      final c = await _createTestContainer(
        fetch: (token, progress) async {
          count++;
          return ModelsDevCatalog.fromJson({
            'openai': {
              'models': {
                'sample': {
                  'cost': {'input': 3, 'output': 15},
                },
              },
            },
          });
        },
      );
      const url = 'https://api.openai.com/v1';
      final ctrl = c.read(appSettingsProvider.notifier);
      const native = ModelPricing(
        currency: PricingCurrency.usd,
        inputPerMillion: 2,
        outputPerMillion: 4,
        source: ModelPricingSource.endpointNative,
      );
      await ctrl.saveEndpointPrices(url, {'native': native});
      await ctrl.setModelPricing(
        url,
        'locked',
        const ModelPricing(
          currency: PricingCurrency.cny,
          inputPerMillion: 6,
          outputPerMillion: 9,
          source: ModelPricingSource.manual,
        ),
      );
      final text = TextEditingController();
      addTearDown(text.dispose);
      const t = DejavuThemeTokens.xuanPaper;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(t),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(
                  MediaQuery.sizeOf(context).width < 400 ? 1.5 : 1,
                ),
              ),
              child: child!,
            ),
            home: Scaffold(
              body: SizedBox(
                width: 780,
                child: Consumer(
                  builder: (context, ref, _) {
                    // The production parent also watches settings on refresh.
                    ref.watch(appSettingsProvider);
                    return ModelAutocompleteField(
                      controller: text,
                      models: const ['sample', 'native', 'locked', 'missing'],
                      endpoint: url,
                      providerId: 'openai',
                      fetchStatus: ModelCatalogFetchStatus.ready,
                      onFetchModels: () {},
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('settings_model_dropdown')));
      await tester.pumpAndSettle();
      Color? dot(String id) =>
          (tester
                      .widget<Container>(find.byKey(ValueKey('price_dot_$id')))
                      .decoration
                  as BoxDecoration)
              .color;
      expect(find.text('目录未更新'), findsOneWidget);
      expect(count, 0);
      expect(find.text(r'$3.00 / $15.00'), findsNothing);
      expect(dot('native'), t.semanticPositive);
      expect(dot('locked'), t.accentPrimary);
      Future<void> waitForPreview() async {
        // File I/O and the decoding isolate need real time between fake frames.
        for (
          var i = 0;
          i < 200 && find.text(r'$3.00 / $15.00').evaluate().isEmpty;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.pumpAndSettle();
      }

      await tester.tap(find.text('更新价格目录'), kind: PointerDeviceKind.mouse);
      await waitForPreview();
      expect(tester.takeException(), isNull);
      expect(ModelAutocompleteField.hasActivePopover, isTrue);
      expect(count, 1);
      expect(find.text(r'$3.00 / $15.00'), findsOneWidget);
      expect(dot('sample'), t.accentAi);
      expect(c.read(appSettingsProvider).pricingFor(url, 'sample'), isNull);
      expect(
        c.read(appSettingsProvider).toBudgetConfig().priceFor(url, 'sample'),
        isNull,
      );
      expect(find.byKey(const ValueKey('price_dot_missing')), findsNothing);
      expect(find.textContaining('未知'), findsNothing);
      expect(c.read(appSettingsProvider).modelsDevSyncedAtMs, isNotNull);
      ModelAutocompleteField.dismissActivePopover();
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(320, 740);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings_model_dropdown')));
      await waitForPreview();
      expect(
        find.byKey(const Key('settings_model_mobile_sheet')),
        findsOneWidget,
      );
      expect(find.text(r'$3.00 / $15.00'), findsOneWidget);
      expect(find.text('更新价格目录'), findsOneWidget);
      expect(count, 1);
      expect(tester.takeException(), isNull);
    },
  );

  group('ModelCatalogMatcher', () {
    test('ranks exact > prefix > boundary > multi-token > subsequence', () {
      const models = <String>[
        'anthropic/claude-opus-4.6',
        'anthropic/claude-sonnet-4.6',
        'anthropic/claude-sonnet-4.6:thinking',
        'openai/gpt-5.4',
        'openai/o4-mini',
        'deepseek/deepseek-r1-0528',
      ];

      final exact = ModelCatalogMatcher.filterAndRank(
        models: models,
        query: 'openai/o4-mini',
      );
      expect(exact.first.id, 'openai/o4-mini');

      final multi = ModelCatalogMatcher.filterAndRank(
        models: models,
        query: 'sonnet 4.6',
      );
      expect(multi.map((m) => m.id).toList(), <String>[
        'anthropic/claude-sonnet-4.6',
        'anthropic/claude-sonnet-4.6:thinking',
      ]);
      expect(multi.first.highlightRanges, isNotEmpty);

      final fuzzy = ModelCatalogMatcher.filterAndRank(
        models: models,
        query: 'cs46',
      );
      expect(fuzzy.first.id, 'anthropic/claude-sonnet-4.6');
    });

    test('filters non-chat models by default unless toggled or queried', () {
      const models = <String>[
        'babbage-002',
        'text-embedding-3-large',
        'whisper-1',
        'tts-1',
        'dall-e-3',
        'gpt-5.4',
        'o4-mini',
      ];

      expect(ModelCatalogMatcher.countNonChat(models), 5);
      expect(ModelCatalogMatcher.firstRecommendedChatModel(models), 'gpt-5.4');

      final defaultList = ModelCatalogMatcher.filterAndRank(
        models: models,
        query: '',
      );
      expect(defaultList.map((m) => m.id).toList(), <String>[
        'gpt-5.4',
        'o4-mini',
      ]);

      final explicitNonChatQuery = ModelCatalogMatcher.filterAndRank(
        models: models,
        query: 'embed',
      );
      expect(explicitNonChatQuery.map((m) => m.id).toList(), <String>[
        'text-embedding-3-large',
      ]);
      expect(explicitNonChatQuery.first.isNonChat, isTrue);

      final includeAll = ModelCatalogMatcher.filterAndRank(
        models: models,
        query: '',
        includeNonChat: true,
      );
      expect(includeAll.length, 7);
      // Chat models stay ahead of non-chat models.
      expect(includeAll.first.isNonChat, isFalse);
      expect(includeAll.last.isNonChat, isTrue);
    });

    test('normalizes base URL keys cleanly', () {
      expect(
        normalizeModelCatalogBaseUrlKey('  https://API.OpenAI.com/v1/// '),
        'https://api.openai.com/v1',
      );
      expect(normalizeModelCatalogBaseUrlKey('   '), '');
    });
  });

  group('ModelAutocompleteField widget interactions', () {
    testWidgets(
      'desktop combobox: fuzzy filter, non-chat toggle, keyboard nav, Esc & custom ID',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1100, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final ctrl = TextEditingController(text: '');
        addTearDown(ctrl.dispose);

        var openSignal = 0;
        var fetchCalls = 0;
        var models = <String>[];
        var status = ModelCatalogFetchStatus.idle;

        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.songYan),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (ctx, setLocalState) => Padding(
                  padding: const EdgeInsets.all(24),
                  child: SizedBox(
                    width: 560,
                    child: ModelAutocompleteField(
                      controller: ctrl,
                      models: models,
                      fetchStatus: status,
                      openSignal: openSignal,
                      onFetchModels: () {
                        fetchCalls++;
                        setLocalState(() {
                          models = const <String>[
                            'babbage-002',
                            'text-embedding-3-large',
                            'anthropic/claude-opus-4.6',
                            'anthropic/claude-sonnet-4.6',
                            'openai/o4-mini',
                          ];
                          status = ModelCatalogFetchStatus.ready;
                          openSignal++;
                        });
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        // Zero implicit fetch on mount.
        expect(fetchCalls, 0);
        expect(find.byKey(const Key('settings_model_popover')), findsNothing);

        // Manual click fetches & opens desktop anchored popover.
        await tester.tap(find.byKey(const Key('settings_list_models')));
        await tester.pumpAndSettle();
        expect(fetchCalls, 1);
        expect(find.byKey(const Key('settings_model_popover')), findsOneWidget);
        expect(find.text('anthropic/claude-sonnet-4.6'), findsOneWidget);
        // Non-chat models hidden by default.
        expect(find.text('text-embedding-3-large'), findsNothing);

        // Reveal non-chat models via footer toggle.
        await tester.tap(
          find.byKey(const Key('settings_model_toggle_nonchat')),
        );
        await tester.pump();
        // Clicking toggle inside popover MUST NOT steal focus or close popover.
        expect(ModelAutocompleteField.hasActivePopover, isTrue);
        expect(find.byKey(const Key('settings_model_popover')), findsOneWidget);
        expect(find.text('text-embedding-3-large'), findsOneWidget);
        expect(find.text('非对话'), findsWidgets);

        // Filter via typing -> keyboard ArrowDown + Enter selects match.
        await tester.enterText(
          find.byKey(const Key('settings_model')),
          'claude',
        );
        await tester.pump();
        expect(find.text('anthropic/claude-opus-4.6'), findsOneWidget);
        expect(find.text('anthropic/claude-sonnet-4.6'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(ctrl.text, 'anthropic/claude-sonnet-4.6');
        expect(ModelAutocompleteField.hasActivePopover, isFalse);
        expect(find.byKey(const Key('settings_model_popover')), findsNothing);

        // Typing custom unknown ID with spaces -> Enter trims & selects cleanly.
        await tester.enterText(
          find.byKey(const Key('settings_model')),
          '  my-private-model  ',
        );
        await tester.pump();
        expect(find.byKey(const Key('settings_model_popover')), findsOneWidget);
        expect(
          find.byKey(const Key('settings_model_use_custom')),
          findsOneWidget,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(ctrl.text, 'my-private-model');
        expect(find.byKey(const Key('settings_model_popover')), findsNothing);

        // Re-open and verify global Esc registry closes ONLY popover, keeping text.
        await tester.tap(find.byKey(const Key('settings_model_dropdown')));
        await tester.pump();
        expect(ModelAutocompleteField.hasActivePopover, isTrue);
        expect(ModelAutocompleteField.dismissActivePopover(), isTrue);
        await tester.pump();
        expect(ModelAutocompleteField.hasActivePopover, isFalse);
        expect(find.byKey(const Key('settings_model_popover')), findsNothing);
        expect(ctrl.text, 'my-private-model');
      },
    );

    testWidgets(
      'desktop popover auto-closes when parent scroll moves anchor out of viewport',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1100, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final ctrl = TextEditingController(text: 'gpt-5.4');
        final scrollCtrl = ScrollController();
        addTearDown(() {
          ctrl.dispose();
          scrollCtrl.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                controller: scrollCtrl,
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: <Widget>[
                      SizedBox(
                        width: 560,
                        child: ModelAutocompleteField(
                          controller: ctrl,
                          models: const <String>['gpt-5.4', 'o4-mini'],
                          fetchStatus: ModelCatalogFetchStatus.ready,
                          onFetchModels: () {},
                        ),
                      ),
                      const SizedBox(height: 1200),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byKey(const Key('settings_model_dropdown')));
        await tester.pump();
        expect(ModelAutocompleteField.hasActivePopover, isTrue);

        scrollCtrl.jumpTo(500);
        await tester.pump();
        expect(ModelAutocompleteField.hasActivePopover, isFalse);
        expect(find.byKey(const Key('settings_model_popover')), findsNothing);
      },
    );

    testWidgets(
      'mobile sheet fast refresh re-opens with updated models without race drop',
      (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() async {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          await tester.binding.setSurfaceSize(null);
        });
        final ctrl = TextEditingController(text: 'gpt-5.4');
        addTearDown(ctrl.dispose);
        var models = <String>['gpt-5.4'];
        var openSignal = 0;
        var refreshCount = 0;

        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (ctx, setLocal) => Padding(
                  padding: const EdgeInsets.all(16),
                  child: ModelAutocompleteField(
                    controller: ctrl,
                    models: models,
                    fetchStatus: ModelCatalogFetchStatus.ready,
                    openSignal: openSignal,
                    onFetchModels: () {
                      refreshCount++;
                      setLocal(() {
                        models = const <String>['gpt-5.4', 'claude-sonnet-4.6'];
                        openSignal++;
                      });
                    },
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byKey(const Key('settings_model_dropdown')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('settings_model_mobile_sheet')),
          findsOneWidget,
        );
        expect(find.text('claude-sonnet-4.6'), findsNothing);

        // Tap refresh inside bottom sheet -> closes, fetches synchronously, re-opens!
        await tester.tap(find.byTooltip('重新拉取模型'));
        await tester.pumpAndSettle();
        expect(refreshCount, 1);
        expect(
          find.byKey(const Key('settings_model_mobile_sheet')),
          findsOneWidget,
        );
        expect(find.text('claude-sonnet-4.6'), findsOneWidget);
      },
    );

    testWidgets(
      'mobile compact viewport uses adaptive bottom sheet and 320dp+1.5x has zero overflow',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 740));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final ctrl = TextEditingController(text: 'gpt-5.4');
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 740),
                textScaler: TextScaler.linear(1.5),
              ),
              child: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: ModelAutocompleteField(
                    controller: ctrl,
                    models: const <String>[
                      'gpt-5.4',
                      'anthropic/claude-sonnet-4.6',
                      'whisper-1',
                    ],
                    fetchStatus: ModelCatalogFetchStatus.ready,
                    onFetchModels: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Open mobile adaptive bottom sheet via dropdown chevron.
        await tester.tap(find.byKey(const Key('settings_model_dropdown')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('settings_model_mobile_sheet')),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const Key('settings_model_sheet_search')),
          'sonnet',
        );
        await tester.pump();
        await tester.tap(find.text('anthropic/claude-sonnet-4.6'));
        await tester.pumpAndSettle();

        expect(ctrl.text, 'anthropic/claude-sonnet-4.6');
        expect(
          find.byKey(const Key('settings_model_mobile_sheet')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('AiEngineSettingsPage integration', () {
    testWidgets(
      'session memory cache, stale URL invalidation, cancellation, 404 & auth errors',
      (tester) async {
        final container = await _createTestContainer();
        await tester.binding.setSurfaceSize(const Size(1100, 1000));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        var fetchCount = 0;
        LlmCancelToken? lastCancelToken;
        Completer<List<String>>? pendingFetch;
        Object? nextError;
        var nextModels = <String>[
          'text-embedding-3-small',
          'deepseek-chat',
          'deepseek-reasoner',
        ];

        LlmProvider? buildStub(AppSettings draft) => _ConfigurableStubLlm(
          onListModels: (token) async {
            fetchCount++;
            lastCancelToken = token;
            if (pendingFetch != null) {
              return pendingFetch.future;
            }
            if (nextError != null) throw nextError;
            return nextModels;
          },
        );

        Future<void> pumpSettings() async {
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: DejavuThemeFactory.materialTheme(
                  DejavuThemeTokens.xuanPaper,
                ),
                home: Scaffold(
                  body: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: AiEngineSettingsPanel(
                      desktopSplit: true,
                      providerBuilder: buildStub,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
        }

        await pumpSettings();

        // Fill Base URL & keep existing custom model untouched on fetch.
        await tester.enterText(
          find.byKey(const Key('settings_base_url')),
          'https://api.deepseek.com/v1',
        );
        await tester.enterText(
          find.byKey(const Key('settings_model')),
          'custom-pinned-model',
        );
        await tester.pump();

        // Manual fetch populates catalog and preserves user's existing model.
        await tester.tap(find.byKey(const Key('settings_list_models')));
        await tester.pumpAndSettle();
        expect(fetchCount, 1);
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('settings_model')))
              .controller!
              .text,
          'custom-pinned-model',
        );
        expect(find.byKey(const Key('settings_model_popover')), findsOneWidget);

        // Close popover & remount page -> session cache hydrates with 0 network calls.
        ModelAutocompleteField.dismissActivePopover();
        await tester.pump();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        // Save baseUrl into settings so remount starts on same URL.
        final saving = container
            .read(appSettingsProvider.notifier)
            .saveLlmConfig(
              aiEnabled: true,
              threadSummaryEnabled: true,
              presetId: 'deepseek',
              baseUrl: 'https://api.deepseek.com/v1',
              model: 'custom-pinned-model',
              contextWindow: 128000,
              maxOutputTokens: 3200,
              dailyTokenLimit: 100000,
              monthlyTokenLimit: 1000000,
              inputPricePerMillion: 0,
              outputPricePerMillion: 0,
              apiKey: 'sk-test',
            );
        var done = false;
        unawaited(
          saving.whenComplete(() {
            done = true;
          }),
        );
        for (var i = 0; i < 100 && !done; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        expect(done, isTrue);
        expect(await saving, isTrue);
        await pumpSettings();
        expect(fetchCount, 1);
        expect(
          find.byKey(const Key('settings_model_dropdown')),
          findsOneWidget,
        );

        // Changing Base URL marks catalog stale and cancels in-flight fetch.
        pendingFetch = Completer<List<String>>();
        await tester.tap(find.byKey(const Key('settings_list_models')));
        await tester.pump();
        expect(lastCancelToken?.isCancelled, isFalse);

        await tester.enterText(
          find.byKey(const Key('settings_base_url')),
          'https://gateway.example.com/v1',
        );
        await tester.pump();
        expect(lastCancelToken?.isCancelled, isTrue);
        expect(find.text('地址已变更 · 请重新拉取'), findsOneWidget);

        // Empty list (404) renders clear non-blocking status.
        pendingFetch = null;
        nextModels = const <String>[];
        await tester.tap(find.byKey(const Key('settings_list_models')));
        await tester.pumpAndSettle();
        expect(find.text('端点未开放 /models · 支持手动填写'), findsOneWidget);

        // Auth error renders specific message.
        nextError = const LlmAuthException('bad key', statusCode: 401);
        await tester.tap(find.byKey(const Key('settings_list_models')));
        await tester.pumpAndSettle();
        expect(find.text('鉴权失败，请检查 API Key（可手动填写）'), findsOneWidget);
      },
    );

    testWidgets('empty Base URL shows inline error instead of network throw', (
      tester,
    ) async {
      final container = await _createTestContainer();
      await tester.binding.setSurfaceSize(const Size(1100, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(16),
                child: AiEngineSettingsPanel(desktopSplit: true),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.enterText(find.byKey(const Key('settings_base_url')), '   ');
      await tester.pump();
      await tester.tap(find.byKey(const Key('settings_list_models')));
      await tester.pump();
      expect(find.text('请先填写 Base URL'), findsOneWidget);
    });
  });
}
