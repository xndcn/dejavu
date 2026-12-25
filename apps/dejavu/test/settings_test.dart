import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show ImageByteFormat, PointerDeviceKind;
import 'package:flutter/gestures.dart' show kSecondaryMouseButton;

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/app_update/app_update.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/forum_image_store.dart';
import 'package:dejavu/core/network_policy_monitor.dart';
import 'package:dejavu/core/ocr_service.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/ai_studio/reader_memory_sheet.dart';
import 'package:dejavu/features/profile/member_dossier_sheet.dart';
import 'package:dejavu/features/profile/profile_widgets.dart';
import 'package:dejavu/core/app.dart';
import 'package:dejavu/features/reader/reader_sheets.dart';
import 'package:dejavu/features/settings/model_price_panel.dart';
import 'package:dejavu/features/settings/usage_ledger_page.dart';
import 'package:dejavu/features/settings/settings_page.dart';
import 'package:dejavu/features/settings/settings_subpages.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/image_fixtures.dart';
import 'support/update_fixture.dart';

class _FailingSecretStore implements SecretStore {
  @override
  Future<String?> readApiKey() async =>
      throw const SecureStorageUnavailableException('libsecret unavailable');
  @override
  Future<void> writeApiKey(String value) async =>
      throw const SecureStorageUnavailableException('libsecret unavailable');
  @override
  Future<void> deleteApiKey() async =>
      throw const SecureStorageUnavailableException('libsecret unavailable');
}

class _SettingsStubLlm implements LlmProvider {
  @override
  String get id => 'openai';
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
  Future<List<String>> listModels({LlmCancelToken? cancelToken}) async =>
      const <String>['gpt-6.1-terra', 'gpt-4o-mini'];
  @override
  Future<Duration> testConnection({LlmCancelToken? cancelToken}) async =>
      const Duration(milliseconds: 145);
  @override
  void close() {}
}

class _SettingsStubAdapter implements UserProfileAdapter {
  _SettingsStubAdapter({
    this.profiles = const <String, UserProfile>{},
    this.userThreads = const <String, UserThreadsPage>{},
    this.threadPage,
  });

  Completer<UserProfile>? pendingProfile;
  bool failNextPage = true;
  bool failReader = false;
  bool failSearch = false;
  int detailRequests = 0;
  bool loggedOut = false;
  final Map<String, UserProfile> profiles;
  final Map<String, UserThreadsPage> userThreads;
  final ThreadPage? threadPage;

  @override
  String get siteId => '4d4y';
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => const <ForumCapability>{
    ForumCapability.userProfile,
  };
  @override
  Stream<SessionState> get sessionChanges => const Stream<SessionState>.empty();
  @override
  Future<Session> login(LoginRequest request) => throw UnimplementedError();
  @override
  Future<Session?> restoreSession() async => null;
  @override
  Future<void> logout() async => loggedOut = true;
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
  }) async {
    final topic = threadPage!;
    return ThreadListPage(
      boardId: boardId,
      page: 1,
      totalPages: 1,
      threads: [
        ThreadSummary(
          id: boardId == '6' ? '60001' : topic.threadId,
          boardId: boardId,
          title: boardId == '6' ? '买卖区样本' : topic.title,
          authorName: 'hummer1114',
          authorId: '141634',
          createdDate: DateTime.utc(2026),
          replyCount: 1,
          viewCount: 3,
          lastPostAt: DateTime.utc(2026),
          lastPosterName: 'buskin',
        ),
      ],
    );
  }

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async {
    if (threadId == '99001') {
      detailRequests++;
      if (failReader) throw const NetworkException('正文请求失败');
      return ThreadPage(
        threadId: threadId,
        boardId: '6',
        title: 'Sony A7C2',
        page: 1,
        totalPages: 1,
        posts: [
          Post(
            id: '99002',
            sortKey: 99002,
            floor: 1,
            authorName: 'buskin',
            authorId: '519842',
            postedAt: DateTime.utc(2026),
            rawHtml: '<p>出售相机正文</p>',
            contentHash: 'cam',
            content: Content([
              TextBlock(const [TextRun('出售相机正文')]),
            ]),
          ),
        ],
      );
    }
    if (threadPage != null) return threadPage!;
    throw UnimplementedError();
  }

  @override
  Future<UserProfile> fetchUserProfile(String userId) async {
    if (pendingProfile != null) return pendingProfile!.future;
    final p = profiles[userId];
    if (p != null) return p;
    return UserProfile(
      userId: userId,
      username: 'user_$userId',
      fetchedAt: DateTime.now().toUtc(),
    );
  }

  @override
  Future<UserThreadsPage> fetchUserThreads(
    String userId, {
    String? pagePath,
    ForumCancellation? cancellation,
  }) async {
    if (failSearch) throw const NetworkException('搜索离线');
    if (pagePath == 'page=2') {
      if (failNextPage) throw const NetworkException('第二页离线');
      return UserThreadsPage(
        userId: userId,
        page: 2,
        totalPages: 2,
        totalCount: 2,
        items: [
          UserThreadItem(
            threadId: '99003',
            title: '作者第二页的主题',
            boardId: '2',
            boardName: 'Discovery',
            authorId: userId,
            authorName: 'buskin',
            createdDate: DateTime.utc(2026),
            replyCount: 0,
            viewCount: 2,
            lastPostAt: DateTime.utc(2026),
            lastPosterName: 'buskin',
          ),
        ],
      );
    }
    return userThreads[userId] ??
        UserThreadsPage(
          userId: userId,
          page: 1,
          totalPages: 1,
          totalCount: 0,
          items: const <UserThreadItem>[],
        );
  }

  @override
  Uri userProfileWebUri(String userId) =>
      Uri.parse('https://www.4d4y.com/forum/space.php?uid=$userId');
  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<void> close() async {}
}

class _PriceLedger implements UsageLedger {
  @override
  Future<void> record(UsageRecord entry) async {}
  @override
  Future<UsageTotals> sumRange(
    DateTime fromInclusive,
    DateTime toExclusive,
  ) async => UsageTotals.zero;
  @override
  Future<double> calibrationFactor(String provider, String model) async => 1;
  @override
  Future<List<UsageRecord>> exportRecords({
    DateTime? fromInclusive,
    DateTime? toExclusive,
  }) async => [
    for (final id in ['m', 'legacy'])
      UsageRecord(
        timestamp: DateTime.now(),
        provider: 'openai',
        model: id,
        feature: id == 'legacy'
            ? AiFeature.priceLookup
            : AiFeature.threadSummary,
        estimatedPromptTokens: 1000000,
        promptTokens: 1000000,
        completionTokens: 100000,
        cachedTokens: 200000,
        estimatedCost: 1.42,
      ),
  ];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<ProviderContainer> _pricingScope() async {
  SharedPreferences.setMockInitialValues({'llmModel': 'm'});
  final prefs = await SharedPreferences.getInstance();
  final c = ProviderContainer(
    overrides: [
      appSettingsProvider.overrideWith(
        () => AppSettingsController(
          prefs: prefs,
          initialSecretStore: MemorySecretStore(),
        ),
      ),
      usageLedgerProvider.overrideWithValue(_PriceLedger()),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

Widget _pricingHome(
  ProviderContainer c,
  DejavuThemeTokens tokens,
  Widget body, {
  double scale = 1,
}) => UncontrolledProviderScope(
  container: c,
  child: MaterialApp(
    theme: DejavuThemeFactory.materialTheme(tokens),
    home: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(scale)),
      child: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: body,
        ),
      ),
    ),
  ),
);

void main() {
  test(
    'default guardrails follow currency and preserve saved preferences',
    () async {
      final c = await _pricingScope();
      final ctrl = c.read(appSettingsProvider.notifier);
      final initial = c.read(appSettingsProvider);
      expect(initial.budgetGuardrailMode, BudgetGuardrailMode.cost);
      expect(initial.dailyCostLimit, 0);
      expect(
        initial.copyWith(llmPresetId: 'ollama').budgetGuardrailMode,
        BudgetGuardrailMode.tokens,
      );
      expect(
        initial.copyWith(dailyTokenLimit: 7500).budgetGuardrailMode,
        BudgetGuardrailMode.tokens,
      );
      for (final currency in [PricingCurrency.cny, PricingCurrency.usd]) {
        await ctrl.setModelPricing(
          initial.llmBaseUrl,
          'm',
          ModelPricing(
            currency: currency,
            inputPerMillion: 1,
            outputPerMillion: 2,
            source: ModelPricingSource.manual,
          ),
        );
        final budget = c.read(appSettingsProvider).toBudgetConfig();
        expect(budget.guardrailMode, BudgetGuardrailMode.cost);
        expect(
          budget.monthlyCostLimit,
          currency == PricingCurrency.cny ? 80 : 15,
        );
      }
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('monthlyCostLimit'), isFalse);
      await ctrl.setGuardrails(
        mode: BudgetGuardrailMode.tokens,
        monthlyCost: 0,
      );
      c.invalidate(appSettingsProvider);
      final restored = c.read(appSettingsProvider);
      expect(restored.budgetGuardrailMode, BudgetGuardrailMode.tokens);
      expect(restored.monthlyCostLimit, 0);
    },
  );

  test(
    'legacy USD migrates once, switches isolate history, catalog and lock survive restart',
    () async {
      SharedPreferences.setMockInitialValues({
        'llmModel': 'M',
        'inputPricePerMillion': 3.0,
        'outputPricePerMillion': 7.0,
      });
      final prefs = await SharedPreferences.getInstance();
      final dir = await Directory.systemTemp.createTemp('dejavu-quote-');
      addTearDown(() => dir.delete(recursive: true));
      Future<ProviderContainer> restart() async {
        final c = ProviderContainer(
          overrides: [
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: prefs,
                supportDirPath: dir.path,
                initialSecretStore: MemorySecretStore(),
              ),
            ),
          ],
        );
        addTearDown(c.dispose);
        return c;
      }

      final c = await restart();
      final old = c.read(appSettingsProvider);
      expect(old.activeModelPricing!.currency, PricingCurrency.usd);
      expect(old.copyWith(llmModel: 'other').activeModelPricing, isNull);
      final ctrl = c.read(appSettingsProvider.notifier);
      await ctrl.saveEndpointPrices(old.llmBaseUrl, {
        'm': const ModelPricing(
          currency: PricingCurrency.usd,
          inputPerMillion: 2,
          outputPerMillion: 5,
          source: ModelPricingSource.endpointNative,
        ),
      });
      await ctrl.saveCatalog(
        ModelsDevCatalog.fromJson({
          'openai': {
            'models': {
              'm': {
                'cost': {'input': 4, 'output': 9},
              },
            },
          },
        }, syncedAtMs: 101),
      );
      await ctrl.setGuardrails(
        mode: BudgetGuardrailMode.cost,
        dailyCost: 6,
        monthlyCost: 35,
      );
      expect(prefs.containsKey('modelsDevCatalogCache'), isFalse);
      expect(prefs.containsKey('modelsDevSyncedAtMs'), isFalse);
      final restore = (await restart()).read(appSettingsProvider);
      expect(restore.activeModelPricing!.inputPerMillion, 3);
      expect(
        restore.toBudgetConfig().priceFor('openai', 'm')!.inputPerMillion,
        3,
      );
      expect(restore.modelsDevSyncedAtMs, 101);
      expect(
        (await ctrl.readPriceCatalog())!.entries.values.single.inputPerMillion,
        4,
      );
      expect(restore.budgetGuardrailMode, BudgetGuardrailMode.cost);
      expect(restore.dailyCostLimit, 6);
      expect(restore.monthlyCostLimit, 35);
      await ctrl.setModelPricing(old.llmBaseUrl, 'm', null);
      expect(
        (await restart())
            .read(appSettingsProvider)
            .activeModelPricing!
            .inputPerMillion,
        2,
      );
      expect(prefs.getDouble('inputPricePerMillion'), 3);
    },
  );

  testWidgets('current model supports only catalog and manual price editing', (
    tester,
  ) async {
    final c = await _pricingScope();
    final s = c.read(appSettingsProvider);
    await tester.pumpWidget(
      _pricingHome(
        c,
        DejavuThemeTokens.xuanPaper,
        ModelPricePanel(endpoint: s.llmBaseUrl, model: s.llmModel),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('未设单价'), findsOneWidget);
    expect(find.text('更新价格目录'), findsOneWidget);
    expect(find.text('联网查价'), findsNothing);
    expect(find.text('采纳并锁定'), findsNothing);
    await tester.enterText(
      find.byKey(const Key('usage_input_price_field')),
      '5',
    );
    await tester.enterText(
      find.byKey(const Key('usage_output_price_field')),
      '8',
    );
    await tester.pumpAndSettle();
    expect(find.text('手改锁定'), findsOneWidget);
    expect(c.read(appSettingsProvider).activeModelPricing!.inputPerMillion, 5);
    expect(find.text('联网查价'), findsNothing);
    await tester.tap(find.text('重置锁定'));
    await tester.pumpAndSettle();
    expect(c.read(appSettingsProvider).activeModelPricing, isNull);
    expect(find.text('未设单价'), findsOneWidget);
  });

  for (final t in [
    DejavuThemeTokens.xuanPaper,
    DejavuThemeTokens.songYan,
    DejavuThemeTokens.xuanQi,
  ]) {
    testWidgets('native amounts and dual budget at 320dp 1.5x ${t.bgCanvas}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final c = await _pricingScope();
      final ctrl = c.read(appSettingsProvider.notifier);
      final s = c.read(appSettingsProvider);
      await ctrl.setModelPricing(
        s.llmBaseUrl,
        'm',
        const ModelPricing(
          currency: PricingCurrency.cny,
          inputPerMillion: 2,
          cacheReadPerMillion: .5,
          outputPerMillion: 3,
          source: ModelPricingSource.manual,
        ),
      );
      await tester.pumpWidget(
        _pricingHome(c, t, const UsageLedgerCard(), scale: 1.5),
      );
      await tester.pumpAndSettle();
      expect(find.text('多币种独立统计 · 不做汇兑'), findsOneWidget);
      expect(find.text('模型查价（归档）'), findsOneWidget);
      expect(find.text(r'+ $1.42'), findsWidgets);
      expect(find.text('月末预计'), findsOneWidget);
      Future<void> tap(String label) async {
        final target = find.text(label).first;
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap('Token 视角');
      expect(find.text('总消耗 TOKENS'), findsOneWidget);
      await tap('费用视角');
      expect(find.text('预算水位护栏 · 按金额 (CNY)'), findsOneWidget);
      await tap('调整预算与单价');
      final monthly = find.byKey(const Key('usage_monthly_limit_field'));
      double monthlyValue() =>
          double.parse(tester.widget<TextField>(monthly).controller!.text);
      expect(monthlyValue(), 80);
      await tap('按 Token');
      expect(find.textContaining('按当前模型约合'), findsWidgets);
      await tap('按金额（推荐）');
      await tester.enterText(
        find.byKey(const Key('usage_daily_limit_field')),
        '3',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('篇长帖总结'), findsWidgets);
      expect(find.text('金额护栏仅统计当前模型同币种消费'), findsOneWidget);
      expect(c.read(appSettingsProvider).dailyCostLimit, 3);
      await tap(r'$ USD');
      expect(monthlyValue(), 15);
      await tap('¥ CNY');
      expect(monthlyValue(), 80);
      await tap('¥30/月');
      expect(c.read(appSettingsProvider).monthlyCostLimit, 30);
      await ctrl.setModelPricing(s.llmBaseUrl, 'm', null);
      await tester.pumpAndSettle();
      expect(find.text('当前模型尚未设单价，金额护栏暂不生效'), findsOneWidget);
      expect(monthlyValue(), 30);
      await tap('改用 Token 护栏');
      expect(
        c.read(appSettingsProvider).budgetGuardrailMode,
        BudgetGuardrailMode.tokens,
      );
      expect(c.read(appSettingsProvider).dailyCostLimit, 3);
      expect(tester.takeException(), isNull);
    });
  }

  test(
    'text-only capability uses endpoint and model key and expires after fourteen days',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var now = DateTime.now();
      ProviderContainer restart() {
        final c = ProviderContainer(
          overrides: [
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: prefs,
                initialSecretStore: MemorySecretStore(),
                clock: () => now,
              ),
            ),
          ],
        );
        addTearDown(c.dispose);
        return c;
      }

      const url = 'https://example.org/v1';
      final first = restart();
      await first
          .read(appSettingsProvider.notifier)
          .recordVision(url, 'model', false);
      final cached = restart().read(appSettingsProvider);
      expect(cached.textOnlyUntil('$url/', 'MODEL'), isNotNull);
      expect(cached.textOnlyUntil(url, 'other'), isNull);
      now = now.add(const Duration(days: 14));
      expect(
        restart().read(appSettingsProvider).textOnlyUntil(url, 'model'),
        isNull,
      );
      await first
          .read(appSettingsProvider.notifier)
          .recordVision(url, 'model', true);
      expect(
        first.read(appSettingsProvider).textOnlyUntil(url, 'model'),
        isNull,
      );
    },
  );

  test(
    'output settings reserve input space and survive configuration reload',
    () async {
      SharedPreferences.setMockInitialValues({
        'contextWindow': 4000,
        'maxOutputTokens': 4000,
        'dailyTokenLimit': 7500,
      });
      final prefs = await SharedPreferences.getInstance();
      ProviderContainer restart() {
        final container = ProviderContainer(
          overrides: [
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: prefs,
                initialSecretStore: MemorySecretStore(),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        return container;
      }

      final first = restart();
      expect(first.read(appSettingsProvider).maxOutputTokens, 3088);
      final settings = first.read(appSettingsProvider);
      await first
          .read(appSettingsProvider.notifier)
          .saveLlmConfig(
            aiEnabled: settings.aiEnabled,
            threadSummaryEnabled: settings.threadSummaryEnabled,
            presetId: settings.llmPresetId,
            baseUrl: settings.llmBaseUrl,
            model: settings.llmModel,
            contextWindow: settings.contextWindow,
            maxOutputTokens: 1600,
            dailyTokenLimit: settings.dailyTokenLimit,
            monthlyTokenLimit: settings.monthlyTokenLimit,
          );
      final reloaded = restart().read(appSettingsProvider).toBudgetConfig();
      expect(reloaded.maxOutputTokens, 1600);
      expect(reloaded.dailyTokenLimit, 7500);
      expect(reloaded.contextWindow, 4000);
    },
  );

  test(
    'restart restores only the chosen secret store and recovers legacy 0600 Linux credentials',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final dir = await Directory.systemTemp.createTemp('dejavu-legacy-mode');
      addTearDown(() => dir.delete(recursive: true));
      final legacy = File0600SecretStore(dir.path);
      await legacy.writeApiKey('test-local-file');
      Future<ProviderContainer> restart(SecretStore initial) async {
        final c = ProviderContainer(
          overrides: [
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: prefs,
                initialSecretStore: initial,
                supportDirPath: dir.path,
              ),
            ),
          ],
        );
        addTearDown(c.dispose);
        await c.read(appSettingsProvider.notifier).loadSecret();
        return c;
      }

      final working = MemorySecretStore();
      await working.writeApiKey('test-keyring');
      expect(
        (await restart(working)).read(appSettingsProvider).apiKey,
        'test-keyring',
      );
      final first = await restart(_FailingSecretStore());
      expect(first.read(appSettingsProvider).apiKey, 'test-local-file');
      expect(
        first.read(appSettingsProvider).secretFallbackMode,
        SecretFallbackMode.file0600,
      );
      final second = await restart(working);
      expect(second.read(appSettingsProvider).apiKey, 'test-local-file');
      await second
          .read(appSettingsProvider.notifier)
          .switchSecretFallback(SecretFallbackMode.memoryOnly);
      expect(
        (await restart(working)).read(appSettingsProvider).apiKey,
        isEmpty,
      );
    },
    skip: !Platform.isLinux,
  );
  test('forum calendar dates retain their year, month and day', () {
    expect(formatShortDate(DateTime.utc(2012, 7, 23)), '2012-07-23');
  });
  for (final saved in [true, false]) {
    testWidgets('photo data modes persist at narrow reading settings width', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 560);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      SharedPreferences.setMockInitialValues({'autoFullImageMode': 'unknown'});
      final prefs = await SharedPreferences.getInstance();
      final controller = AppSettingsController(
        prefs: prefs,
        initialSecretStore: _FailingSecretStore(),
      );
      final container = ProviderContainer(
        overrides: [appSettingsProvider.overrideWith(() => controller)],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(20),
                child: AppearanceSettingsPanel(),
              ),
            ),
          ),
        ),
      );
      expect(
        container.read(appSettingsProvider).autoFullImageMode,
        AutoFullImageMode.wifiOrEthernet,
      );
      final behaviorTab = find.descendant(
        of: find.byKey(const Key('appearance_subtab_control')),
        matching: find.text('行为、微图与扩展'),
      );
      await tester.tap(behaviorTab);
      await tester.pumpAndSettle();
      final control = find.byKey(const Key('auto_full_image_mode'));
      await tester.ensureVisible(control);
      await tester.pumpAndSettle();
      for (final (label, mode, explanation) in [
        ('关闭', AutoFullImageMode.off, '点击「加载原图」'),
        ('始终开启', AutoFullImageMode.always, '包括移动数据网络'),
        ('仅 Wi-Fi 或有线', AutoFullImageMode.wifiOrEthernet, '连接 Wi-Fi 或有线网络'),
      ]) {
        await tester.tap(
          find.descendant(of: control, matching: find.text(label)),
        );
        await tester.pumpAndSettle();
        expect(container.read(appSettingsProvider).autoFullImageMode, mode);
        expect(prefs.getString('autoFullImageMode'), mode.name);
        expect(find.textContaining(explanation), findsOneWidget);
      }
      final reopened = ProviderContainer(
        overrides: [
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: _FailingSecretStore(),
            ),
          ),
        ],
      );
      addTearDown(reopened.dispose);
      expect(
        reopened.read(appSettingsProvider).autoFullImageMode,
        AutoFullImageMode.wifiOrEthernet,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'photo preview follows system brightness and preserves saved dimming ($saved)',
      (tester) async {
        SharedPreferences.setMockInitialValues({'dimImagesInDarkMode': saved});
        tester.platformDispatcher.platformBrightnessTestValue =
            Brightness.light;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        final prefs = await SharedPreferences.getInstance();
        await tester.binding.setSurfaceSize(const Size(320, 540));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        tester.platformDispatcher.textScaleFactorTestValue = 1.5;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final boundary = GlobalKey();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appSettingsProvider.overrideWith(
                () => AppSettingsController(
                  prefs: prefs,
                  initialSecretStore: MemorySecretStore(),
                ),
              ),
            ],
            child: MaterialApp(
              theme: DejavuThemeFactory.materialTheme(
                DejavuThemeTokens.xuanPaper,
              ),
              darkTheme: DejavuThemeFactory.materialTheme(
                DejavuThemeTokens.xuanQi,
              ),
              home: Scaffold(
                body: RepaintBoundary(
                  key: boundary,
                  child: const SingleChildScrollView(
                    child: AppearanceSettingsPanel(),
                  ),
                ),
              ),
            ),
          ),
        );
        final image = find.descendant(
          of: find.byType(AppearanceSettingsPanel),
          matching: find.byType(Image),
        );
        expect(image, findsOneWidget);
        expect(find.text('画廊原图'), findsNothing);
        await tester.runAsync(
          () => precacheImage(
            tester.widget<Image>(image).image,
            tester.element(image),
          ),
        );
        await tester.pumpAndSettle();
        // Switch Mode 3 drawer to 配图排布 tab
        final mediaTab = find.descendant(
          of: find.byKey(const Key('typography_drawer_tabs')),
          matching: find.text('配图排布'),
        );
        await tester.ensureVisible(mediaTab);
        await tester.tap(mediaTab);
        await tester.pumpAndSettle();
        final toggle = find.byKey(const ValueKey('dim_images_switch'));
        Future<void> checkPreview({
          required bool dark,
          required bool dim,
        }) async {
          await tester.pumpAndSettle();
          final control = tester.widget<EditorialSwitch>(toggle);
          expect(control.onChanged != null, dark);
          expect(control.value, dim);
          await tester.ensureVisible(image);
          await tester.pumpAndSettle();
          final surface =
              boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final point = surface.globalToLocal(
            tester.getRect(image).topRight + const Offset(-6, 6),
          );
          final color = await tester.runAsync(() async {
            final bitmap = await surface.toImage();
            try {
              final bytes = (await bitmap.toByteData(
                format: ImageByteFormat.rawRgba,
              ))!;
              return bytes.getUint32(
                (point.dy.floor() * bitmap.width + point.dx.floor()) * 4,
              );
            } finally {
              bitmap.dispose();
            }
          });
          expect(color, dim ? 0xd1d1d1ff : 0xffffffff);
        }

        await checkPreview(dark: false, dim: false);
        await tester.ensureVisible(toggle);
        await tester.tap(toggle);
        expect(prefs.getBool('dimImagesInDarkMode'), saved);
        tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
        await checkPreview(dark: true, dim: saved);
        await tester.ensureVisible(toggle);
        await tester.tap(toggle);
        await checkPreview(dark: true, dim: !saved);
        tester.platformDispatcher.platformBrightnessTestValue =
            Brightness.light;
        await checkPreview(dark: false, dim: false);
        expect(prefs.getBool('dimImagesInDarkMode'), !saved);
        tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
        await checkPreview(dark: true, dim: !saved);
      },
    );
  }

  testWidgets('reading share labels sum to 100 for a 7:1 split', (
    tester,
  ) async {
    final insights = ReadingInsightsSnapshot(
      totalThreadsRead: 8,
      totalActiveSeconds: 0,
      weekActiveSeconds: 0,
      weekThreadsOpened: 8,
      hourlySeconds: List.filled(24, 0),
      hourlyOpens: List.filled(24, 0),
      dailyHeatmap: [],
      boardShares: const [
        BoardReadingShare(
          boardId: '2',
          label: 'Discovery',
          readCount: 7,
          fraction: .875,
        ),
        BoardReadingShare(
          boardId: '6',
          label: 'Buy & Sell',
          readCount: 1,
          fraction: .125,
        ),
      ],
      aiSummaryCount: 0,
      aiDigestCount: 0,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
        home: Scaffold(body: CircadianRhythmChart(insights: insights)),
      ),
    );
    expect(find.text('Discovery 88%'), findsOneWidget);
    expect(find.text('Buy & Sell 12%'), findsOneWidget);
  });

  testWidgets(
    'image cache management keeps reading progress and usage records',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final adapter = _SettingsStubAdapter();
      final scheduler = RequestScheduler();
      addTearDown(scheduler.close);
      final repo = ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: scheduler,
        reparser: const DiscuzIsolateReparser(useIsolate: false),
      );
      final ledger = DriftUsageLedger(db);
      await repo.saveReadProgress(
        threadId: 't_keep',
        lastReadPostId: 'p_keep',
        lastReadSortKey: 1,
      );
      await ledger.record(
        UsageRecord(
          timestamp: DateTime.now().toUtc(),
          siteId: '4d4y',
          provider: 'fixture',
          model: 'fixture',
          feature: AiFeature.threadSummary,
          estimatedPromptTokens: 400,
          promptTokens: 420,
          completionTokens: 180,
        ),
      );
      const photo = ForumImageSource('https://forum.test/forum/settings.png');
      final images = (await tester.runAsync(ImageStoreFixture.create))!;
      addTearDown(() {
        images.store.dispose();
        images.dio.close(force: true);
        images.directory.deleteSync(recursive: true);
      });
      await tester.runAsync(() async {
        images.http.reply(photo.fullUrl, await photoBytes(60, 40));
        expect(await images.store.ensureFullImage(photo), isNotNull);
      });

      final deps = AppDependencies(
        adapter: adapter,
        database: db,
        scheduler: scheduler,
        repository: repo,
        prefetcher: Prefetcher(repo),
        summaryStore: DriftSummaryStore(db),
        hotRadarStore: DriftHotRadarStore(db),
        dailyDigestStore: DriftDailyDigestStore(db),
        usageLedger: ledger,
        cacheEvictor: CacheEvictor(db),
        historyPruner: HistoryPruner(db),
        avatarCache: AvatarDiskCache(null),
        imageStore: images.store,
        prefs: prefs,
        secretStore: _FailingSecretStore(),
      );
      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: deps.secretStore,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: StorageAccountSettingsPanel(onLoggedOut: () {}),
              ),
            ),
          ),
        ),
      );
      await settleImageFrames(tester);
      final clearImages = find.byKey(const Key('clear_image_cache'));
      await tester.ensureVisible(clearImages);
      await tester.pumpAndSettle();
      expect(find.textContaining('· 1 张'), findsOneWidget);
      await tester.tap(clearImages);
      await tester.pumpAndSettle();
      expect(await tester.runAsync(images.store.inspectStats), (
        fileCount: 1,
        totalBytes: images.store.cached(photo.fullUrl)!.bytes,
      ));
      await tester.runAsync(() => tester.tap(find.text('确认执行')));
      // Deleting real files can outlast a single frame batch on busy runners.
      final cleared = find.text('已清空图片缓存');
      for (var i = 0; i < 50 && cleared.evaluate().isEmpty; i++) {
        await settleImageFrames(tester);
      }
      expect(cleared, findsOneWidget);
      expect(find.textContaining('· 0 张'), findsOneWidget);
      expect(
        (await tester.runAsync(
          () => repo.loadReadProgress('t_keep'),
        ))?.lastReadPostId,
        'p_keep',
      );
      expect(
        (await tester.runAsync(
          () => ledger.sumRange(
            DateTime.now().toUtc().subtract(const Duration(days: 1)),
            DateTime.now().toUtc().add(const Duration(days: 1)),
          ),
        ))?.totalTokens,
        600,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(db.close);
    },
  );

  testWidgets(
    'SettingsPage handles libsecret fallback dialog, tests connection, exports RFC 4180 CSV, and clears cache without losing read progress',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'enabledRootBoardsBySite': '{"4d4y":["2","6"]}',
      });
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync('dejavu_settings_test_');
      final exportDir = Directory('${tmp.path}/exports');
      final adapter = _SettingsStubAdapter();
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
      final ledger = DriftUsageLedger(db);
      await ledger.record(
        UsageRecord(
          timestamp: DateTime.now().toUtc(),
          siteId: '4d4y',
          provider: 'openai',
          model: 'gpt-6.1-terra',
          feature: AiFeature.threadSummary,
          estimatedPromptTokens: 400,
          promptTokens: 420,
          completionTokens: 180,
        ),
      );
      await repo.saveReadProgress(
        threadId: 't_keep',
        lastReadPostId: 'p_keep',
        lastReadSortKey: 1,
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
        usageLedger: ledger,
        cacheEvictor: CacheEvictor(db),
        historyPruner: HistoryPruner(db),
        avatarCache: AvatarDiskCache(tmp),
        prefs: prefs,
        secretStore: _FailingSecretStore(),
        supportDirPath: tmp.path,
      );
      addTearDown(() {
        scheduler.close();
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: deps.secretStore,
              supportDirPath: tmp.path,
            ),
          ),
        ],
      );

      await tester.binding.setSurfaceSize(const Size(1100, 1200));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: SettingsPage(
                onLoggedOut: () {},
                providerBuilder: (_) => _SettingsStubLlm(),
                csvExportDirectoryOverride: exportDir,
              ),
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump();

      // Switch to AI Engine secondary panel in desktop Master-Detail
      await tester.tap(find.byKey(const Key('me_menu_ai')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump();

      // List models + test connection
      await tester.ensureVisible(find.byKey(const Key('settings_list_models')));
      await tester.tap(find.byKey(const Key('settings_list_models')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump();
      expect(find.text('gpt-6.1-terra'), findsWidgets);

      await tester.ensureVisible(
        find.byKey(const Key('settings_test_connection')),
      );
      await tester.tap(find.byKey(const Key('settings_test_connection')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump();
      expect(find.text('连接正常 · 145ms'), findsOneWidget);

      // Expand progressive disclosure Advanced section to edit maxOutputTokens
      final advToggle = find.byKey(const Key('settings_ai_advanced_toggle'));
      await tester.ensureVisible(advToggle);
      await tester.tap(advToggle);
      await tester.pumpAndSettle();

      final maxOutput = find.byKey(const Key('settings_max_output_tokens'));
      await tester.ensureVisible(maxOutput);
      expect(tester.widget<TextField>(maxOutput).controller!.text, '3200');
      await tester.enterText(maxOutput, '4096');
      await tester.pump();
      expect(find.text('请输入 200–4000 之间的整数'), findsOneWidget);
      expect(
        tester
            .widget<EditorialButton>(find.byKey(const Key('settings_save_llm')))
            .onPressed,
        isNull,
      );
      await tester.enterText(maxOutput, '2048');
      await tester.pump();
      // Save with failing libsecret -> explicit fallback dialog -> choose 0600 file!
      await tester.enterText(
        find.byKey(const Key('settings_api_key')),
        'sk-test-1234',
      );
      await tester.ensureVisible(find.byKey(const Key('settings_save_llm')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings_save_llm')));
      await tester.pump();
      for (var i = 0; i < 100 && prefs.getInt('maxOutputTokens') != 2048; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 200));

      expect(prefs.getInt('maxOutputTokens'), 2048);
      expect(find.text('系统密钥环不可用'), findsOneWidget);
      await tester.tap(find.byKey(const Key('fallback_file_0600')));
      await tester.pump(const Duration(milliseconds: 300));
      for (
        var i = 0;
        i < 100 && !File('${tmp.path}/llmApiKey.secret').existsSync();
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 300));

      // Switch to 联网与提示词 tab for unified ReaderMemorySheet & PromptWorkshop
      final webPromptsTab = find.descendant(
        of: find.byKey(const Key('ai_settings_subtab_control')),
        matching: find.text('联网与提示词'),
      );
      await tester.ensureVisible(webPromptsTab);
      await tester.tap(webPromptsTab);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('settings_user_interests')), findsNothing);
      expect(
        find.byKey(const Key('settings_reader_memory_summary')),
        findsOneWidget,
      );
      final openMemoryBtn = find.byKey(
        const Key('settings_open_reader_memory'),
      );
      await tester.ensureVisible(openMemoryBtn);
      await tester.tap(openMemoryBtn);
      await tester.pumpAndSettle();
      final pinInput = find.byKey(const Key('reader_memory_pin_input'));
      await tester.ensureVisible(pinInput);
      await tester.enterText(pinInput, 'NAS 与摄影');
      await tester.tap(find.byKey(const Key('reader_memory_pin_add_btn')));
      await tester.pumpAndSettle();
      expect(find.text('NAS 与摄影'), findsOneWidget);
      Navigator.of(tester.element(pinInput)).pop();
      await tester.pumpAndSettle();
      expect(find.textContaining('置顶 1 条'), findsOneWidget);

      final workshop = find.text('提示词工坊 · 已自定义 0/38 项');
      await tester.ensureVisible(workshop);
      await tester.pumpAndSettle();
      await tester.tap(workshop);
      await tester.pumpAndSettle();
      expect(find.text('工具与联网策略'), findsOneWidget);
      expect(find.text('内部控制语 · 高级'), findsOneWidget);
      expect(find.text('工具定义与 Schema · 高级'), findsOneWidget);
      expect(find.text('推荐追问刷新'), findsOneWidget);
      expect(find.text('单楼快捷解读'), findsOneWidget);
      expect(find.text('单帖联网策略'), findsOneWidget);
      expect(find.text('情报联网策略'), findsOneWidget);
      expect(find.text('AI 搜索与全站问答'), findsOneWidget);
      expect(find.text('工具 · sql（只读语义视图）'), findsOneWidget);
      expect(find.text('{{user_interests}}'), findsNothing);
      final core = find.widgetWithText(TextField, '核心编辑指令');
      await tester.ensureVisible(core);
      await tester.enterText(core, '优先关注 ');
      await tester.ensureVisible(find.text('{{board_name}}'));
      await tester.tap(find.text('{{board_name}}'));
      await tester.pump();
      for (final scene in ['综合脉络', '争议与正反方', '综合脉络']) {
        final button = find.widgetWithText(EditorialButton, scene);
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
        if (scene == '综合脉络') {
          expect(
            tester.widget<TextField>(core).controller!.text,
            '优先关注 {{board_name}}',
          );
        }
      }
      expect(await DriftPromptOverrideStore(db).list(), isEmpty);
      await tester.ensureVisible(find.text('预览最终拼装'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('预览最终拼装'));
      await tester.pumpAndSettle();
      expect(find.textContaining('优先关注 示例版块'), findsOneWidget);
      expect(find.text('对比出厂默认'), findsOneWidget);
      await tester.tap(find.text('对比出厂默认'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SelectableText>(find.byType(SelectableText).last).data,
        contains('提炼主题背景、核心结论与主要分歧'),
      );
      Navigator.of(tester.element(find.byType(SelectableText).last)).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(
        (await DriftPromptOverrideStore(
          db,
        ).load(AiPromptKey.summaryStandard))!.customInstruction,
        '优先关注 {{board_name}}',
      );
      await tester.tap(find.text('恢复默认'));
      await tester.pump();
      expect(await DriftPromptOverrideStore(db).list(), hasLength(1));
      await tester.tap(find.text('确认恢复默认？'));
      await tester.pumpAndSettle();
      expect(await DriftPromptOverrideStore(db).list(), isEmpty);

      // Verify unknown-variable warning & policy-only editor without fullOverride toggle.
      final webPolicyBtn = find.widgetWithText(EditorialButton, '单帖联网策略');
      await tester.ensureVisible(webPolicyBtn);
      await tester.tap(webPolicyBtn);
      await tester.pumpAndSettle();
      expect(find.text('自定义完整系统提示词'), findsNothing);
      await tester.ensureVisible(core);
      await tester.enterText(core, '优先查证官方参数 {{invalid_placeholder}}');
      await tester.pump();
      expect(find.textContaining('{{invalid_placeholder}}'), findsWidgets);
      expect(find.textContaining('包含当前场景未提供的占位符'), findsOneWidget);
      await tester.ensureVisible(find.text('保存'));
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(
        (await DriftPromptOverrideStore(
          db,
        ).load(AiPromptKey.agentWebThreadPolicy))!.customInstruction,
        '优先查证官方参数 {{invalid_placeholder}}',
      );
      await tester.tap(find.text('恢复默认'));
      await tester.pump();
      await tester.tap(find.text('确认恢复默认？'));
      await tester.pumpAndSettle();
      expect(await DriftPromptOverrideStore(db).list(), isEmpty);

      // Verify search filter, tool schema warning, JSON validation, and save/resetAll.
      final searchField = find.byKey(const Key('prompt_workshop_search'));
      await tester.ensureVisible(searchField);
      await tester.enterText(searchField, 'toolSql');
      await tester.pumpAndSettle();
      final toolBtn = find.widgetWithText(EditorialButton, '工具 · sql（只读语义视图）');
      expect(toolBtn, findsOneWidget);
      await tester.tap(toolBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('高级工具定义'), findsOneWidget);
      final schemaSwitch = find.byKey(
        const Key('prompt_workshop_schema_switch'),
      );
      await tester.ensureVisible(schemaSwitch);
      await tester.tap(schemaSwitch);
      await tester.pumpAndSettle();
      expect(find.text('解锁编辑参数 JSON Schema？'), findsOneWidget);
      await tester.tap(find.text('确认解锁'));
      await tester.pumpAndSettle();
      final schemaEditor = find.byKey(
        const Key('prompt_workshop_schema_editor'),
      );
      await tester.ensureVisible(schemaEditor);
      await tester.enterText(schemaEditor, '{bad json');
      await tester.pump();
      expect(find.textContaining('JSON Schema 校验失败'), findsOneWidget);
      expect(
        tester
            .widget<EditorialButton>(find.widgetWithText(EditorialButton, '保存'))
            .onPressed,
        isNull,
      );
      await tester.enterText(
        schemaEditor,
        '{"type":"object","properties":{"query":{"type":"string","description":"只读SQL"}},"required":["query"]}',
      );
      await tester.pump();
      expect(find.textContaining('JSON Schema 校验失败'), findsNothing);
      await tester.ensureVisible(find.text('保存'));
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(
        (await DriftPromptOverrideStore(
          db,
        ).load(AiPromptKey.toolSql))?.fullOverride,
        isTrue,
      );
      final resetAllBtn = find.text('全部恢复默认');
      await tester.ensureVisible(resetAllBtn);
      await tester.tap(resetAllBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认全部恢复'));
      await tester.pumpAndSettle();
      expect(await DriftPromptOverrideStore(db).list(), isEmpty);
      await tester.enterText(searchField, '');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('返回 AI 引擎'));
      await tester.tap(find.text('返回 AI 引擎'));
      await tester.pumpAndSettle();
      expect(
        container.read(appSettingsProvider).secretFallbackMode,
        SecretFallbackMode.file0600,
      );
      expect(File('${tmp.path}/llmApiKey.secret').existsSync(), isTrue);

      // Switch to 用量与预算 tab for UsageLedger narrow check & CSV export
      final usageTab = find.descendant(
        of: find.byKey(const Key('ai_settings_subtab_control')),
        matching: find.text('用量与预算'),
      );
      await tester.ensureVisible(usageTab);
      await tester.tap(usageTab);
      await tester.pumpAndSettle();

      await tester.binding.setSurfaceSize(const Size(320, 720));
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      final useTokens = find.text('改用 Token 护栏');
      await tester.ensureVisible(useTokens);
      await tester.pumpAndSettle();
      await tester.tap(useTokens);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('本月预算'));
      expect(find.textContaining('600 /'), findsWidgets);
      expect(tester.takeException(), isNull);
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await tester.binding.setSurfaceSize(const Size(1100, 1200));
      await tester.pumpAndSettle();

      // Export RFC 4180 CSV inside AI & Usage Ledger panel
      await tester.ensureVisible(find.byKey(const Key('export_usage_csv')));
      await tester.pump();
      // The button writes and flushes a real file. Await its wired handler
      // before checking both the on-disk result and the completion banner.
      final exportButton = tester.widget<EditorialButton>(
        find.byKey(const Key('export_usage_csv')),
      );
      await tester.runAsync(exportButton.onPressed! as Future<void> Function());
      await tester.pump();
      final csvFiles = exportDir.listSync().whereType<File>().toList();
      expect(csvFiles.length, 1);
      final csvText = csvFiles.first.readAsStringSync();
      expect(csvText, contains('gpt-6.1-terra'));
      expect(csvText, contains('threadSummary'));
      expect(
        find.textContaining('已导出 RFC 4180 CSV', skipOffstage: false),
        findsOneWidget,
      );

      // Switch to Storage & Account panel -> Clear post cache preserves read_state!
      await tester.tap(find.byKey(const Key('me_menu_storage')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump();

      await tester.tap(find.byKey(const Key('settings_clear_cache')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认执行'));
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
      }
      await tester.pump();
      final progress = await tester.runAsync(
        () => repo.loadReadProgress('t_keep'),
      );
      expect(progress?.lastReadPostId, 'p_keep');

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => db.close());
      container.dispose();
      await tester.binding.setSurfaceSize(null);
    },
  );

  testWidgets(
    'toggling serif headings updates SettingsPage masthead and live specimen title with bundled CJK serif fallback',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'enabledRootBoardsBySite': '{"4d4y":["2","6"]}',
      });
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync('dejavu_serif_test_');
      final adapter = _SettingsStubAdapter();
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
      addTearDown(() {
        scheduler.close();
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: deps.secretStore,
              supportDirPath: tmp.path,
            ),
          ),
        ],
      );

      await tester.binding.setSurfaceSize(const Size(1100, 1200));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Consumer(
            builder: (context, ref, _) {
              final s = ref.watch(appSettingsProvider);
              return MaterialApp(
                theme: DejavuThemeFactory.materialTheme(
                  s.themePreference == DejavuThemePreference.xuanQi
                      ? DejavuThemeTokens.xuanQi
                      : DejavuThemeTokens.xuanPaper,
                  bodyFontSize: s.bodyFontSize,
                  readingRhythm: s.readingRhythm,
                  useSerifHeadings: s.useSerifHeadings,
                ),
                home: Scaffold(
                  body: SettingsPage(
                    onLoggedOut: () {},
                    providerBuilder: (_) => _SettingsStubLlm(),
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open Appearance & Typography panel
      await tester.tap(find.byKey(const Key('me_menu_appearance')));
      await tester.pumpAndSettle();

      const previewTitle = '克制的字距与留白，让长帖拥有精装书的呼吸感';
      var specimen = tester.widget<Text>(find.text(previewTitle));
      var masthead = tester.widget<Text>(find.text('我的档案'));
      expect(specimen.style?.fontFamily, DejavuFonts.serif);
      expect(
        specimen.style?.fontFamilyFallback,
        contains(DejavuFonts.serifCjk),
      );
      expect(masthead.style?.fontFamily, DejavuFonts.serif);
      expect(
        masthead.style?.fontFamilyFallback,
        contains(DejavuFonts.serifCjk),
      );

      // A compact detail and the desktop column share the selected section.
      await tester.binding.setSurfaceSize(const Size(800, 760));
      await tester.pumpAndSettle();
      expect(find.text('TYPOGRAPHY & BEHAVIOR'), findsOneWidget);
      await tester.binding.setSurfaceSize(const Size(1100, 1200));
      await tester.pumpAndSettle();
      expect(find.text('TYPOGRAPHY & BEHAVIOR'), findsNothing);
      expect(find.text(previewTitle), findsOneWidget);
      expect(
        container.read(meWorkspaceSectionProvider),
        MeWorkspaceSection.appearance,
      );

      // Switch to 行为、微图与扩展 tab to test trade & resume switches
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('appearance_subtab_control')),
          matching: find.text('行为、微图与扩展'),
        ),
      );
      await tester.pumpAndSettle();

      final tradeSwitch = find.byKey(const ValueKey('trade_extension_switch'));
      expect(container.read(tradeExtensionProvider).applies('63'), isTrue);
      await tester.ensureVisible(tradeSwitch);
      await tester.tap(tradeSwitch);
      await tester.pumpAndSettle();
      container.invalidate(appSettingsProvider);
      expect(container.read(tradeExtensionProvider).applies('63'), isFalse);
      expect(container.read(boardCatalogProvider).rootOf('63'), '6');
      await tester.tap(tradeSwitch);
      await tester.pumpAndSettle();
      expect(container.read(tradeExtensionProvider).applies('63'), isTrue);

      expect(container.read(appSettingsProvider).resumeReadingPosition, isTrue);
      await tester.tap(find.byKey(const ValueKey('resume_reading_switch')));
      await tester.pumpAndSettle();
      container.invalidate(appSettingsProvider);
      expect(
        container.read(appSettingsProvider).resumeReadingPosition,
        isFalse,
      );
      await tester.pumpAndSettle();

      // Switch back to 排印与实时预览 tab
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('appearance_subtab_control')),
          matching: find.text('排印与实时预览'),
        ),
      );
      await tester.pumpAndSettle();

      final first = find.textContaining('窗边的光');
      final second = find.textContaining('隔了几天');

      // Open 字号与节奏 drawer tab
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('typography_drawer_tabs')),
          matching: find.text('字号与节奏'),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        container.read(appSettingsProvider).readingRhythm,
        DejavuReadingRhythm.standard,
      );
      expect(container.read(appSettingsProvider).dimImagesInDarkMode, isTrue);
      expect(tester.widget<Text>(first).style!.height, 1.72);
      await tester.tap(find.text('放宽'));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(first).style!.height, 1.78);
      expect(tester.widget<Text>(second).style!.height, 1.78);
      expect(find.textContaining('px · 稍松'), findsWidgets);

      // Switch to 纸面主题 drawer tab and pick 玄漆
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('typography_drawer_tabs')),
          matching: find.text('纸面主题'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('玄漆').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('玄漆').last);
      await tester.pumpAndSettle();

      // Switch to 配图排布 drawer tab and toggle dim_images_switch
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('typography_drawer_tabs')),
          matching: find.text('配图排布'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('dim_images_switch')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('dim_images_switch')));
      await tester.pumpAndSettle();
      await prefs.reload();
      container.invalidate(appSettingsProvider);
      expect(
        container.read(appSettingsProvider).readingRhythm,
        DejavuReadingRhythm.slightlyLoose,
      );
      expect(container.read(appSettingsProvider).dimImagesInDarkMode, isFalse);
      await prefs.setInt('readingRhythm', 42);
      container.invalidate(appSettingsProvider);
      expect(
        container.read(appSettingsProvider).readingRhythm,
        DejavuReadingRhythm.standard,
      );
      await tester.pumpAndSettle();

      // Switch to 字号与节奏 drawer tab and toggle off serif headings
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('typography_drawer_tabs')),
          matching: find.text('字号与节奏'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('serif_headings_switch')));
      await tester.pumpAndSettle();

      expect(container.read(appSettingsProvider).useSerifHeadings, isFalse);
      specimen = tester.widget<Text>(find.text(previewTitle));
      masthead = tester.widget<Text>(find.text('我的档案'));
      expect(specimen.style?.fontFamily, DejavuFonts.sans);
      expect(specimen.style?.fontFamilyFallback, DejavuFonts.sansFallback);
      expect(masthead.style?.fontFamily, DejavuFonts.sans);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => db.close());
      container.dispose();
      await tester.binding.setSurfaceSize(null);
    },
  );

  testWidgets(
    'Editorial Dossier displays real 4D4Y self profile, heatmap, 24h rhythm, footprint drill-down, and mobile secondary menus',
    (tester) async {
      final now = DateTime.now().toUtc();
      SharedPreferences.setMockInitialValues(<String, Object>{
        'session_site_id': '4d4y',
        'session_user_id': '699960',
        'session_username': 'testuser',
      });
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync('dejavu_dossier_test_');
      final adapter = _SettingsStubAdapter(
        profiles: <String, UserProfile>{
          '699960': UserProfile(
            userId: '699960',
            username: 'testuser',
            fetchedAt: now,
            userGroup: '初级会员',
            postLevelTitle: '刚开始',
            postCount: 57,
            digestCount: 0,
            credits: 120,
            onlineHours: 224.17,
            monthlyOnlineHours: 13.33,
            registeredAt: DateTime.utc(2012, 7, 23),
          ),
        },
      );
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
      final statsStore = ProfileStatsStore(db);

      await db
          .into(db.threadMetaTable)
          .insert(
            ThreadMetaTableCompanion.insert(
              siteId: '4d4y',
              threadId: 't_read_1',
              boardId: '2',
              title: '深度评测：Linux 桌面主力三年体验',
              authorName: 'hummer1114',
              authorId: '141634',
              createdDateMs: now.millisecondsSinceEpoch,
              lastPostAtMs: now.millisecondsSinceEpoch,
              lastPosterName: 'buskin',
              fetchedAtMs: now.millisecondsSinceEpoch,
            ),
          );
      await repo.saveReadProgress(
        threadId: 't_read_1',
        lastReadPostId: 'p18',
        lastReadSortKey: 18,
      );
      await statsStore.recordReadingActivity(
        siteId: '4d4y',
        at: DateTime(2026, 11, 27, 22, 15),
        openedDelta: 3,
        activeSecondsDelta: 900,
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
        profileStatsStore: statsStore,
        supportDirPath: tmp.path,
      );
      addTearDown(() {
        scheduler.close();
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: deps.secretStore,
              supportDirPath: tmp.path,
            ),
          ),
        ],
      );

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(412, 915);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      ThreadSelection? openedSelection;
      await tester.binding.setSurfaceSize(const Size(412, 915));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: SettingsPage(
                onLoggedOut: () {},
                onOpenThread: (sel) => openedSelection = sel,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pumpAndSettle();

      final capsule = find.byKey(const Key('update_capsule'));
      expect(capsule, findsNothing);
      await prefs.setString(
        'appUpdateCachedReleaseJson',
        jsonEncode(updateJson(tag: newerTag)),
      );
      final updates = container.read(appUpdateProvider);
      await updates.initialize();
      await tester.pumpAndSettle();
      expect(find.text('升级 $newerTag'), findsOneWidget);
      final scroll = Scrollable.of(tester.element(capsule)).position;
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('me_menu_storage')));
      await tester.pumpAndSettle();
      final iconXs = <double>{};
      final titleXs = <double>{};
      for (final name in ['appearance', 'on_device', 'ai', 'storage']) {
        final row = find.byKey(Key('me_menu_$name'));
        iconXs.add(
          tester
              .getCenter(
                find.descendant(of: row, matching: find.byType(Icon)).first,
              )
              .dx,
        );
        titleXs.add(
          tester
              .getTopLeft(
                find.descendant(of: row, matching: find.byType(Text)).first,
              )
              .dx,
        );
      }
      expect(iconXs, hasLength(1));
      expect(titleXs, hasLength(1));
      expect(
        tester.getSize(find.byKey(const Key('update_spine'))),
        const Size(3, 24),
      );
      scroll.jumpTo(0);
      await tester.pumpAndSettle();
      final hit = tester.getRect(capsule);
      final face = tester.getRect(
        find.descendant(of: capsule, matching: find.byType(Container)).first,
      );
      expect(hit.height, 40);
      expect(face.height, 28);
      expect(face.center, hit.center);
      await tester.tapAt(hit.topCenter + const Offset(0, 2));
      await tester.pumpAndSettle();
      expect(find.text('应用与账号'), findsOneWidget);
      for (final title in ['版本与更新', '本地存储', '账号与诊断']) {
        expect(find.text(title), findsOneWidget);
      }
      expect(find.text('临时安装包缓存'), findsNothing);
      await updates.skip();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(capsule, findsNothing);

      // Verify 4D4Y self profile & local telemetry (single footprint entry on top asset card;
      // duplicate bottom recent-footprint section removed)
      expect(find.text('testuser'), findsOneWidget);
      expect(find.text('57'), findsOneWidget);
      expect(find.text('224h'), findsOneWidget);
      expect(find.text('24 小时阅读节律'), findsOneWidget);
      expect(find.byKey(const Key('me_asset_card_footprint')), findsOneWidget);
      expect(find.byKey(const Key('me_open_all_footprint')), findsNothing);
      expect(find.text('近期阅读足迹'), findsNothing);

      final response = adapter.pendingProfile = Completer<UserProfile>();
      bool refreshDone = false;
      final refresh = tester
          .widget<RefreshIndicator>(find.byType(RefreshIndicator))
          .onRefresh()
          .whenComplete(() {
            refreshDone = true;
          });
      await tester.pump();
      expect(refreshDone, isFalse);
      response.completeError(const NetworkException('档案刷新失败'));
      await tester.pumpAndSettle();
      await refresh;
      expect(find.text('档案刷新失败'), findsOneWidget);
      expect(find.text('testuser'), findsOneWidget);

      final titleRow = find.byKey(
        const ValueKey<String>('footprint_row_t_read_1'),
      );
      final market6Row = find.byKey(
        const ValueKey<String>('footprint_row_market-6'),
      );
      final market63Row = find.byKey(
        const ValueKey<String>('footprint_row_market-63'),
      );
      Future<void> checkFootprintEntry(bool resume) async {
        await container
            .read(appSettingsProvider.notifier)
            .setResumeReadingPosition(resume);
        await tester.pumpAndSettle();
        openedSelection = null;
        await tester.ensureVisible(titleRow);
        await tester.pumpAndSettle();
        await tester.tap(titleRow);
        await tester.pumpAndSettle();
        expect(openedSelection?.threadId, 't_read_1');
        expect(
          openedSelection?.locator,
          resume ? const ContainingPost('p18') : const PageNumber(1),
        );
      }

      for (final board in ['6', '63']) {
        await repo.markThreadRead(
          ThreadSummary(
            id: 'market-$board',
            boardId: board,
            title: '足迹样本 $board',
            authorName: 'A',
            authorId: 'a',
            createdDate: now,
            replyCount: 2,
            viewCount: 5,
            lastPostAt: now.add(Duration(minutes: board == '6' ? 30 : 10)),
            lastPosterName: 'A',
          ),
        );
      }
      // Drill down into FootprintPage via the single top asset card
      await tester.ensureVisible(
        find.byKey(const Key('me_asset_card_footprint')),
      );
      await tester.tap(find.byKey(const Key('me_asset_card_footprint')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(find.text('FOOTPRINT'), findsOneWidget);
      // No delete button in footprint rows
      expect(find.byTooltip('移除该条足迹'), findsNothing);
      // Contextual find bar starts collapsed behind the fixed top-right search anchor.
      expect(
        find.byKey(const Key('footprint_find_toggle_btn')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('footprint_search_field')), findsNothing);
      expect(find.byKey(const Key('footprint_filter_btn')), findsOneWidget);
      expect(find.byKey(const Key('footprint_sort_toggle')), findsOneWidget);
      // Filter by board via dropdown sheet
      await tester.tap(find.byKey(const Key('footprint_filter_btn')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('footprint_filter_board_6')),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(market6Row, findsOneWidget);
      expect(market63Row, findsNothing);

      // Switch to board 63 then reset filters
      await tester.tap(find.byKey(const Key('footprint_filter_btn')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('footprint_filter_board_63')),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(market6Row, findsNothing);
      expect(market63Row, findsOneWidget);

      await tester.tap(find.byKey(const Key('footprint_filter_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('footprint_filter_reset_btn')));
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(market6Row, findsOneWidget);
      expect(market63Row, findsOneWidget);

      // Sort dual-segment toggle switches recentRead -> lastReply
      await tester.tap(find.byKey(const Key('footprint_sort_reply')));
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      final board6Top = tester.getTopLeft(market6Row).dy;
      final board63Top = tester.getTopLeft(market63Row).dy;
      expect(board6Top, lessThan(board63Top));

      // Expand contextual find bar on demand, filter matching titles & clear restores all.
      await tester.tap(find.byKey(const Key('footprint_find_toggle_btn')));
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('footprint_search_field')),
        'Linux',
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(titleRow, findsOneWidget);
      expect(market6Row, findsNothing);
      await tester.tap(find.byKey(const Key('footprint_search_clear')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      await checkFootprintEntry(false);
      await checkFootprintEntry(true);
      expect(find.text('FOOTPRINT'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        container.read(meWorkspaceSectionProvider),
        MeWorkspaceSection.overview,
      );

      // Drill down into Appearance secondary page on mobile
      await tester.scrollUntilVisible(
        find.byKey(const Key('me_menu_appearance')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('me_menu_appearance')));
      await tester.pumpAndSettle();
      expect(find.text('DISCOVERY · 实时排印画布'), findsOneWidget);

      final detailContext = tester.element(find.text('TYPOGRAPHY & BEHAVIOR'));
      expect(
        ModalRoute.of(detailContext)!.popDisposition,
        RoutePopDisposition.doNotPop,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        container.read(meWorkspaceSectionProvider),
        MeWorkspaceSection.overview,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => db.close());
      container.dispose();
      await tester.binding.setSurfaceSize(null);
    },
  );

  for (final wide in [true, false]) {
    testWidgets(
      'member dossier opens shared author feed, retries and returns (wide=$wide)',
      (tester) async {
        final now = DateTime.now().toUtc();
        SharedPreferences.setMockInitialValues(<String, Object>{
          'enabledRootBoardsBySite': '{"4d4y":["2","6"]}',
          'ocr.guidePromptSeen': true,
          'semantic.guidePromptSeen': true,
        });
        final prefs = await SharedPreferences.getInstance();
        final db = DejavuDatabase(NativeDatabase.memory());
        final tmp = Directory.systemTemp.createTempSync('dejavu_member_test_');

        final threadPage = ThreadPage(
          threadId: '3259384',
          title: '苏州旅游汇总',
          boardId: '2',
          page: 1,
          totalPages: 1,
          posts: <Post>[
            Post(
              id: '101',
              sortKey: 101,
              floor: 1,
              authorName: 'hummer1114',
              authorId: '141634',
              postedAt: now,
              content: Content(<Block>[
                TextBlock(<Inline>[const TextRun('楼主正文内容')]),
              ]),
              rawHtml: '<p>楼主正文内容</p>',
              contentHash: 'h1',
              authorPreview: const AuthorPreview(
                userId: '141634',
                username: 'hummer1114',
                userGroup: '西方失落～',
                postCount: 36527,
                digestCount: 1,
                onlineHours: 14544,
              ),
            ),
            Post(
              id: '102',
              sortKey: 102,
              floor: 2,
              authorName: 'buskin',
              authorId: '519842',
              postedAt: now,
              content: Content(<Block>[
                TextBlock(<Inline>[const TextRun('二楼路人回复内容')]),
              ]),
              rawHtml: '<p>二楼路人回复内容</p>',
              contentHash: 'h2',
              authorPreview: const AuthorPreview(
                userId: '519842',
                username: 'buskin',
                userGroup: '中级会员',
                postCount: 412,
                onlineHours: 320,
              ),
            ),
          ],
        );

        final adapter = _SettingsStubAdapter(
          threadPage: threadPage,
          profiles: <String, UserProfile>{
            '519842': UserProfile(
              userId: '519842',
              username: 'buskin',
              fetchedAt: now,
              userGroup: '中级会员',
              postCount: 412,
              digestCount: 2,
              credits: 88,
              onlineHours: 320,
              buyerCredit: 5,
              sellerCredit: 3,
            ),
          },
          userThreads: <String, UserThreadsPage>{
            '519842': UserThreadsPage(
              userId: '519842',
              page: 1,
              totalPages: 2,
              totalCount: 2,
              nextPagePath: 'page=2',
              items: <UserThreadItem>[
                UserThreadItem(
                  threadId: '99001',
                  title: '[出] Sony A7C2 银色 ¥11200 包邮',
                  boardId: '6',
                  boardName: 'Buy & Sell',
                  authorId: '519842',
                  authorName: 'buskin',
                  createdDate: now,
                  replyCount: 12,
                  viewCount: 300,
                  lastPostAt: now,
                  lastPosterName: 'alice',
                  tradeSignal: const TradeSignal(
                    kind: TradeKind.sell,
                    priceText: '¥11200',
                    isFreeShipping: true,
                  ),
                ),
              ],
            ),
          },
        );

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
        final statsStore = ProfileStatsStore(db);

        // Seed local intersection: user previously read a Buy & Sell post by buskin
        await db
            .into(db.threadMetaTable)
            .insert(
              ThreadMetaTableCompanion.insert(
                siteId: '4d4y',
                threadId: '88001',
                boardId: '6',
                title: '[已出] ThinkPad X1 Nano ¥4500',
                authorName: 'buskin',
                authorId: '519842',
                createdDateMs: now.millisecondsSinceEpoch,
                lastPostAtMs: now.millisecondsSinceEpoch,
                lastPosterName: 'buskin',
                fetchedAtMs: now.millisecondsSinceEpoch,
              ),
            );
        await repo.saveReadProgress(
          threadId: '88001',
          lastReadPostId: 'p88',
          lastReadSortKey: 1,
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
          profileStatsStore: statsStore,
          supportDirPath: tmp.path,
        );
        addTearDown(() {
          scheduler.close();
          if (tmp.existsSync()) tmp.deleteSync(recursive: true);
        });

        final container = ProviderContainer(
          overrides: [
            appDependenciesProvider.overrideWithValue(deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: prefs,
                initialSecretStore: deps.secretStore,
                supportDirPath: tmp.path,
              ),
            ),
          ],
        );

        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = wide
            ? const Size(1100, 960)
            : const Size(412, 915);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const DejavuApp(
              initialLocation: '/',
              enableWindowControls: false,
            ),
          ),
        );
        Future<void> settle() async {
          await tester.pump();
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 60)),
          );
          await tester.pumpAndSettle();
        }

        await settle();
        final capsule = find.byKey(const Key('debug_hud_capsule'));
        if (!wide) {
          await container.read(appSettingsProvider.notifier).setDebugHud(true);
          await settle();
          await tester.dragFrom(
            tester.getCenter(capsule),
            const Offset(-235, 320),
          );
          await settle();
          expect(tester.getRect(capsule).left, lessThan(30));
          final element = tester.element(capsule);
          final anchor = tester.getTopLeft(capsule);
          await tester.tap(find.byKey(const ValueKey('feed_3259384')));
          for (final step in [0, 16, 80, 160, 300]) {
            await tester.pump(Duration(milliseconds: step));
            expect(capsule, findsOneWidget);
            expect(
              tester.element(capsule),
              same(element),
              reason: 'reader transition must not recreate the capsule',
            );
            expect((tester.getTopLeft(capsule) - anchor).distance, lessThan(1));
          }
          await settle();
          await tester.tap(capsule);
          await settle();
          await tester.binding.handlePopRoute();
          await settle();
          expect(container.read(hudExpandedProvider), isFalse);
          expect(
            find.byKey(const ValueKey('floor_avatar_102')),
            findsOneWidget,
          );
          await tester.binding.handlePopRoute();
          await settle();
          expect(tester.element(capsule), same(element));
          expect((tester.getTopLeft(capsule) - anchor).distance, lessThan(1));
          container.read(activeNavTabProvider.notifier).set(2);
          container
              .read(meWorkspaceSectionProvider.notifier)
              .set(MeWorkspaceSection.onDevice);
          // Allow the real file checks to finish before settling the loading hairline.
          await tester.pump();
          for (var i = 0; i < 20; i++) {
            if (container.read(ocrServiceProvider).ready) break;
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await tester.pump(const Duration(milliseconds: 16));
          }
          await settle();
          final openOcr = find.byKey(const Key('device_open_ocr'));
          await tester.tap(openOcr);
          await settle();
          expect(find.byKey(const Key('device_detail_ocr')), findsOneWidget);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await settle();
          expect(openOcr, findsOneWidget);
          await tester.tap(openOcr);
          await settle();
          await tester.binding.handlePopRoute();
          await settle();
          expect(openOcr, findsOneWidget);
          expect(
            container.read(meWorkspaceSectionProvider),
            MeWorkspaceSection.onDevice,
          );
          await tester.binding.handlePopRoute();
          await settle();
          expect(
            container.read(meWorkspaceSectionProvider),
            MeWorkspaceSection.overview,
          );
          container
              .read(meWorkspaceSectionProvider.notifier)
              .set(MeWorkspaceSection.storage);
          await settle();
          expect(find.text('应用与账号'), findsOneWidget);
          // Leave the cache action exposed when expanding the floating HUD.
          await tester.drag(capsule, const Offset(0, 480));
          await settle();
          await tester.tap(capsule);
          await settle();
          // A confirmation sheet above an expanded HUD consumes Back first.
          await tester.tap(find.byKey(const Key('settings_clear_cache')));
          await settle();
          expect(find.text('确认执行'), findsOneWidget);
          expect(capsule, findsNothing);
          await tester.binding.handlePopRoute();
          await settle();
          expect(container.read(hudExpandedProvider), isTrue);
          expect(capsule, findsOneWidget);
          await tester.binding.handlePopRoute();
          await settle();
          expect(container.read(hudExpandedProvider), isFalse);
          expect(
            container.read(meWorkspaceSectionProvider),
            MeWorkspaceSection.storage,
          );
          await tester.binding.handlePopRoute();
          await settle();
          expect(
            container.read(meWorkspaceSectionProvider),
            MeWorkspaceSection.overview,
          );
          container.read(activeNavTabProvider.notifier).set(0);
          await settle();
        }
        await tester.tap(find.byKey(const ValueKey('feed_3259384')));
        await settle();

        // Tap #2 floor author avatar (buskin)
        await tester.tap(
          find.byKey(const ValueKey<String>('floor_avatar_102')),
        );
        await tester.pumpAndSettle();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pumpAndSettle();

        // Verify Member Dossier rendered 4D4Y profile + local Buy & Sell intersection
        expect(find.text('MEMBER DOSSIER · 4D4Y'), findsOneWidget);
        if (!wide) expect(capsule, findsNothing);
        expect(find.text('412'), findsOneWidget);
        final thinkpad = find.text('[已出] ThinkPad X1 Nano ¥4500');
        await tester.scrollUntilVisible(
          thinkpad,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(thinkpad, findsOneWidget);
        final openTopics = find.byKey(const Key('member_dossier_load_threads'));
        await tester.ensureVisible(openTopics);
        await tester.tap(openTopics);
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pumpAndSettle();
        final secondPageTitle = find.textContaining('作者第二页的主题');
        final cameraTitle = find.textContaining('[出] Sony A7C2 银色 ¥11200 包邮');
        expect(cameraTitle, findsOneWidget);

        expect(find.text('buskin 的主题'), findsOneWidget);
        expect(find.text('MEMBER DOSSIER · 4D4Y'), findsNothing);
        expect(find.byKey(const ValueKey('feed_99001')), findsOneWidget);
        if (wide) {
          final rect = tester.getRect(find.byKey(const ValueKey('feed_99001')));
          final click = Offset(rect.right - 12, rect.center.dy);
          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
            buttons: kSecondaryMouseButton,
          );
          await mouse.down(click);
          await mouse.up();
          await settle();
          expect(
            tester.getRect(find.byType(PopupMenuItem<String>).first).left,
            closeTo(click.dx, 3),
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await settle();
          await mouse.removePointer();
        } else {
          adapter.failReader = true;
          await tester.tap(find.byKey(const Key('feed_unread_toggle')));
          await tester.tap(find.byKey(const ValueKey('feed_99001')));
          await settle();
          expect(find.text('正文请求失败'), findsOneWidget);
          await tester.binding.handlePopRoute();
          await settle();
          expect(find.byKey(const ValueKey('feed_99001')), findsOneWidget);
          expect(
            await tester.runAsync(() => repo.loadReadProgress('99001')),
            isNull,
          );
          adapter.failReader = false;
          await tester.tap(find.byKey(const Key('feed_unread_toggle')));
          await settle();
        }
        final next = find.text('加载下一页');
        await tester.ensureVisible(next);
        await tester.tap(next);
        await tester.pumpAndSettle();
        expect(find.text('第二页离线'), findsOneWidget);
        expect(cameraTitle, findsOneWidget);
        adapter.failNextPage = false;
        await tester.ensureVisible(find.text('重试下一页'));
        await tester.tap(find.text('重试下一页'));
        await tester.pumpAndSettle();
        expect(find.text('第二页离线'), findsNothing);
        expect(secondPageTitle, findsOneWidget);
        expect(cameraTitle, findsOneWidget);
        if (wide) {
          tester.view.physicalSize = const Size(720, 900);
          await settle();
          expect(secondPageTitle, findsOneWidget);
          tester.view.physicalSize = const Size(1100, 960);
          await settle();
          expect(find.text('buskin 的主题'), findsOneWidget);
        }
        await tester.tap(find.byKey(const ValueKey('feed_99001')));
        await settle();
        expect(find.text('出售相机正文'), findsOneWidget);
        if (wide) {
          final requests = adapter.detailRequests;
          await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
          await settle();
          expect(adapter.detailRequests, greaterThan(requests));
        }
        if (!wide) {
          await tester.binding.handlePopRoute();
          await settle();
          expect(find.text('buskin 的主题'), findsOneWidget);
        }
        if (wide) {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        } else {
          await tester.tap(find.byTooltip('返回').first);
        }
        await settle();
        if (wide) {
          await tester.tap(find.byKey(const ValueKey('feed_3259384')));
          await settle();
        }
        await tester.tap(find.byKey(const ValueKey('floor_avatar_102')));
        await settle();
        await tester.ensureVisible(
          find.byKey(const Key('member_dossier_only_author')),
        );

        // Tap "本帖只看 TA" -> closes drawer & filters thread to only buskin's floor!
        await tester.tap(find.byKey(const Key('member_dossier_only_author')));
        await tester.pumpAndSettle();

        expect(find.text('二楼路人回复内容'), findsOneWidget);
        expect(find.text('楼主正文内容'), findsNothing);
        if (wide) {
          expect(find.text('只看 buskin'), findsOneWidget);
          expect(
            find.byKey(const Key('reader_view_filter_clear_btn')),
            findsOneWidget,
          );
        }

        if (wide) {
          await tester.tap(find.byKey(const ValueKey('floor_avatar_102')));
          await settle();
          await tester.tap(openTopics);
          await settle();
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await settle();
          await tester.enterText(
            find.byKey(const Key('command_palette_input')),
            'Buy',
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await settle();
          expect(find.text('buskin 的主题'), findsNothing);
          expect(
            find.descendant(
              of: find.byKey(const ValueKey('feed_60001')),
              matching: find.text('买卖区样本'),
            ),
            findsOneWidget,
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
          await settle();
          await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
          await settle();
          expect(
            find.descendant(
              of: find.byKey(const ValueKey('feed_60001')),
              matching: find.text('买卖区样本'),
            ),
            findsOneWidget,
          );
        } else {
          adapter.failSearch = true;
          await tester.tap(find.byKey(const ValueKey('floor_avatar_102')));
          await settle();
          await tester.ensureVisible(openTopics);
          await tester.tap(openTopics);
          await settle();
          expect(secondPageTitle, findsOneWidget);
        }
        // Verify reading_activity recorded the thread open
        final insights = await tester.runAsync(
          () => statsStore.loadReadingInsights('4d4y'),
        );
        expect(insights!.weekThreadsOpened, greaterThanOrEqualTo(1));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(() => db.close());
        container.dispose();
        await tester.binding.setSurfaceSize(null);
      },
      variant: TargetPlatformVariant.only(
        wide ? TargetPlatform.linux : TargetPlatform.android,
      ),
    );
  }

  testWidgets(
    'merge consecutive images switch defaults on and persists across reloads',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final secretStore = MemorySecretStore();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: prefs,
                initialSecretStore: secretStore,
              ),
            ),
          ],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(16),
                child: AppearanceSettingsPanel(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final mediaDrawerTab = find.descendant(
        of: find.byKey(const Key('typography_drawer_tabs')),
        matching: find.text('配图排布'),
      );
      await tester.ensureVisible(mediaDrawerTab);
      await tester.tap(mediaDrawerTab);
      await tester.pumpAndSettle();

      expect(find.text('连续多图/多视频合并排布'), findsOneWidget);
      final toggle = find.byKey(
        const ValueKey('merge_consecutive_images_switch'),
      );
      expect(toggle, findsOneWidget);
      expect(tester.widget<EditorialSwitch>(toggle).value, isTrue);

      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<EditorialSwitch>(toggle).value, isFalse);
      expect(prefs.getBool('mergeConsecutiveImages'), isFalse);

      // Re-mount a fresh controller backed by the same SharedPreferences.
      final reloaded = ProviderContainer(
        overrides: [
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: secretStore,
            ),
          ),
        ],
      );
      addTearDown(reloaded.dispose);
      expect(
        reloaded.read(appSettingsProvider).mergeConsecutiveImages,
        isFalse,
      );
    },
  );

  testWidgets(
    'Hybrid web search mode, SearXNG URL, and opt-in r.jina.ai toggle persist cleanly',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final adapter = _SettingsStubAdapter();
      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      addTearDown(scheduler.close);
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
        avatarCache: AvatarDiskCache(null),
        prefs: prefs,
        secretStore: MemorySecretStore(),
      );
      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: deps.secretStore,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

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
                child: AiEngineSettingsPanel(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default: apiMode == auto, reasoningEffort == medium, webSearchMode == auto, allowJinaReader == false.
      expect(container.read(appSettingsProvider).llmApiMode, LlmApiMode.auto);
      expect(
        container.read(appSettingsProvider).llmReasoningEffort,
        LlmReasoningEffort.medium,
      );
      expect(
        container.read(appSettingsProvider).webSearchMode,
        AiWebSearchMode.auto,
      );
      expect(container.read(appSettingsProvider).allowJinaReader, isFalse);

      // Expand Advanced section on 引擎连接 tab for API mode & reasoning effort
      await tester.tap(find.byKey(const Key('settings_ai_advanced_toggle')));
      await tester.pumpAndSettle();

      final apiModeControl = find.byKey(const Key('settings_llm_api_mode'));
      await tester.ensureVisible(apiModeControl);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: apiModeControl, matching: find.text('Responses')),
      );
      await tester.pumpAndSettle();
      expect(
        container.read(appSettingsProvider).llmApiMode,
        LlmApiMode.responses,
      );
      expect(prefs.getString('llmApiMode'), 'responses');

      final reasoningControl = find.byKey(
        const Key('settings_llm_reasoning_effort'),
      );
      await tester.ensureVisible(reasoningControl);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: reasoningControl, matching: find.text('轻思')),
      );
      await tester.pumpAndSettle();
      expect(
        container.read(appSettingsProvider).llmReasoningEffort,
        LlmReasoningEffort.low,
      );
      expect(prefs.getString('llmReasoningEffort'), 'low');

      // Switch to 联网与提示词 tab for web search, SearXNG, and Jina controls
      final webTab = find.descendant(
        of: find.byKey(const Key('ai_settings_subtab_control')),
        matching: find.text('联网与提示词'),
      );
      await tester.ensureVisible(webTab);
      await tester.pumpAndSettle();
      await tester.tap(webTab);
      await tester.pumpAndSettle();

      final modeControl = find.byKey(const Key('settings_web_search_mode'));
      await tester.ensureVisible(modeControl);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: modeControl, matching: find.text('仅端侧免 Key')),
      );
      await tester.pumpAndSettle();
      expect(
        container.read(appSettingsProvider).webSearchMode,
        AiWebSearchMode.clientOnly,
      );

      final searxField = find.byKey(const Key('settings_searxng_url'));
      await tester.ensureVisible(searxField);
      await tester.enterText(searxField, 'https://searx.local');

      final jinaSwitch = find.byKey(const Key('settings_allow_jina_switch'));
      await tester.ensureVisible(jinaSwitch);
      await tester.pumpAndSettle();
      await tester.tap(jinaSwitch);
      await tester.pumpAndSettle();

      expect(container.read(appSettingsProvider).allowJinaReader, isTrue);
      expect(
        container.read(appSettingsProvider).searxngUrl,
        'https://searx.local',
      );
      expect(prefs.getString('aiWebSearchMode'), 'clientOnly');
      expect(prefs.getString('aiSearxngUrl'), 'https://searx.local');
      expect(prefs.getBool('aiAllowJinaReader'), isTrue);

      // Re-mount controller and verify reload of apiMode & reasoningEffort.
      final reloaded = ProviderContainer(
        overrides: [
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: deps.secretStore,
            ),
          ),
        ],
      );
      addTearDown(reloaded.dispose);
      expect(
        reloaded.read(appSettingsProvider).llmApiMode,
        LlmApiMode.responses,
      );
      expect(
        reloaded.read(appSettingsProvider).llmReasoningEffort,
        LlmReasoningEffort.low,
      );

      // Narrow 320dp + 1.5x scale check -> zero overflow.
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(320, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Negotiated protocol cache persists with 14-day TTL and active testConnection probe displays & saves resolved protocol',
    (tester) async {
      OpenAiCompatibleProvider.clearNegotiatedCapabilities();
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final adapter = _SettingsStubAdapter();
      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      addTearDown(scheduler.close);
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
        avatarCache: AvatarDiskCache(null),
        prefs: prefs,
        secretStore: MemorySecretStore(),
      );

      // 1. Unit check: record, reload, and 14-day TTL expiry.
      final t0 = DateTime.utc(2026, 12, 1, 10, 0);
      await AppSettingsController.writeNegotiatedProtocol(
        prefs,
        baseUrl: 'https://proxy.example.com/v1/',
        model: 'GPT-6.1-Terra',
        protocol: LlmResolvedProtocol.chatCompletions,
        now: t0,
      );
      expect(
        AppSettingsController.readNegotiatedProtocols(
          prefs,
          now: t0.add(const Duration(days: 13)),
        )[OpenAiCompatibleProvider.negotiationKey(
          'https://proxy.example.com/v1',
          'gpt-6.1-terra',
        )],
        LlmResolvedProtocol.chatCompletions,
      );
      expect(
        AppSettingsController.readNegotiatedProtocols(
          prefs,
          now: t0.add(const Duration(days: 15)),
        ),
        isEmpty,
      );

      // 2. Live HTTP server where /v1/responses returns 404 and /v1/chat/completions succeeds.
      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = _PassThroughHttpOverrides();
      addTearDown(() => HttpOverrides.global = prevOverrides);
      final chatServed = Completer<void>();
      final server = (await tester.runAsync(() async {
        final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        s.listen((req) async {
          await utf8.decodeStream(req);
          req.response.persistentConnection = false;
          req.response.headers.contentType = ContentType.json;
          if (req.uri.path.endsWith('/responses')) {
            req.response.statusCode = 404;
            req.response.write(
              jsonEncode({
                'error': {'message': 'Unknown URL /v1/responses'},
              }),
            );
            await req.response.close();
            return;
          }
          req.response.write(
            jsonEncode({
              'id': 'c_probe',
              'object': 'chat.completion',
              'created': 1700000000,
              'model': 'legacy-chat-model',
              'choices': [
                {
                  'index': 0,
                  'message': {'role': 'assistant', 'content': 'OK'},
                  'finish_reason': 'stop',
                },
              ],
              'usage': {
                'prompt_tokens': 4,
                'completion_tokens': 2,
                'total_tokens': 6,
              },
            }),
          );
          await req.response.close();
          if (!chatServed.isCompleted) chatServed.complete();
        });
        return s;
      }))!;
      addTearDown(() => server.close(force: true));

      final serverBase = 'http://${server.address.host}:${server.port}/v1';
      await prefs.setString('llmBaseUrl', serverBase);
      await prefs.setString('llmModel', 'legacy-chat-model');
      await prefs.setString('llmApiMode', LlmApiMode.auto.name);

      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: deps.secretStore,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.binding.setSurfaceSize(const Size(1100, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: SettingsPage(
                onLoggedOut: () {},
                providerBuilder: (draft) => OpenAiCompatibleProvider(
                  apiKey: 'sk-probe-test',
                  baseUrl: draft.llmBaseUrl,
                  model: draft.llmModel,
                  apiMode: draft.llmApiMode,
                  reasoningEffort: draft.llmReasoningEffort,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('me_menu_ai')));
      await tester.pumpAndSettle();

      // Expand Advanced section to view auto-negotiated protocol status.
      await tester.tap(find.byKey(const Key('settings_ai_advanced_toggle')));
      await tester.pumpAndSettle();

      // Initially unprobed in auto mode.
      expect(
        find.byKey(const Key('settings_negotiated_protocol_status')),
        findsOneWidget,
      );
      expect(find.textContaining('尚未探测当前模型协议'), findsOneWidget);

      // Click Test Connection -> probes Responses (404) -> falls back to Chat Completions!
      final testBtn = find.byKey(const Key('settings_test_connection'));
      await tester.ensureVisible(testBtn);
      await tester.pumpAndSettle();
      await tester.tap(testBtn);
      for (var i = 0; i < 20; i++) {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        if (find
            .textContaining('连接正常 · Chat Completions（已自动回落）')
            .evaluate()
            .isNotEmpty) {
          break;
        }
      }
      await tester.pumpAndSettle();

      expect(
        find.textContaining('连接正常 · Chat Completions（已自动回落）'),
        findsOneWidget,
      );
      expect(find.textContaining('已缓存自动协商：Chat Completions'), findsOneWidget);
      expect(
        container
            .read(appSettingsProvider)
            .negotiatedProtocolFor(serverBase, 'legacy-chat-model'),
        LlmResolvedProtocol.chatCompletions,
      );
    },
  );

  test(
    'AppSettingsController migrates legacy paper/obsidian preferences and cycles three traditional Chinese themes',
    () async {
      // Legacy 'paper' -> xuanPaper
      SharedPreferences.setMockInitialValues(<String, Object>{
        'themePreference': 'paper',
      });
      var prefs = await SharedPreferences.getInstance();
      var container = ProviderContainer(
        overrides: [
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: MemorySecretStore(),
            ),
          ),
        ],
      );
      expect(
        container.read(appSettingsProvider).themePreference,
        DejavuThemePreference.xuanPaper,
      );
      // Cycle: xuanPaper -> songYan -> xuanQi -> xuanPaper
      await container.read(appSettingsProvider.notifier).toggleThemeQuick();
      expect(
        container.read(appSettingsProvider).themePreference,
        DejavuThemePreference.songYan,
      );
      await container.read(appSettingsProvider.notifier).toggleThemeQuick();
      expect(
        container.read(appSettingsProvider).themePreference,
        DejavuThemePreference.xuanQi,
      );
      await container.read(appSettingsProvider.notifier).toggleThemeQuick();
      expect(
        container.read(appSettingsProvider).themePreference,
        DejavuThemePreference.xuanPaper,
      );
      container.dispose();

      // Legacy 'obsidian' -> xuanQi
      SharedPreferences.setMockInitialValues(<String, Object>{
        'themePreference': 'obsidian',
      });
      prefs = await SharedPreferences.getInstance();
      container = ProviderContainer(
        overrides: [
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: MemorySecretStore(),
            ),
          ),
        ],
      );
      expect(
        container.read(appSettingsProvider).themePreference,
        DejavuThemePreference.xuanQi,
      );
      container.dispose();

      // Unknown value -> system, and system toggles to xuanPaper (when dark) / xuanQi (when light)
      SharedPreferences.setMockInitialValues(<String, Object>{
        'themePreference': 'unknown_legacy_theme',
      });
      prefs = await SharedPreferences.getInstance();
      container = ProviderContainer(
        overrides: [
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: MemorySecretStore(),
            ),
          ),
        ],
      );
      expect(
        container.read(appSettingsProvider).themePreference,
        DejavuThemePreference.system,
      );
      await container
          .read(appSettingsProvider.notifier)
          .toggleThemeQuick(currentlyDark: true);
      expect(
        container.read(appSettingsProvider).themePreference,
        DejavuThemePreference.xuanPaper,
      );
      await container
          .read(appSettingsProvider.notifier)
          .updateAppearance(themePreference: DejavuThemePreference.system);
      await container
          .read(appSettingsProvider.notifier)
          .toggleThemeQuick(currentlyDark: false);
      expect(
        container.read(appSettingsProvider).themePreference,
        DejavuThemePreference.xuanQi,
      );
      container.dispose();
    },
  );

  testWidgets(
    'DejavuApp maps system light/dark to xuanPaper/xuanQi and supports songYan darkTheme',
    (tester) async {
      final tmp = Directory.systemTemp.createTempSync('dejavu_theme_map_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      SharedPreferences.setMockInitialValues(<String, Object>{
        'themePreference': 'system',
      });
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      addTearDown(scheduler.close);
      final adapter = _SettingsStubAdapter();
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
      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: MemorySecretStore(),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      // System light -> xuanPaper
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const DejavuApp(
            initialLocation: '/login',
            enableWindowControls: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      var resolved = DejavuThemeTokens.of(
        tester.element(find.byType(Scaffold).first),
      );
      expect(resolved.bgCanvas, DejavuThemeTokens.xuanPaper.bgCanvas);

      // System dark -> xuanQi
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();
      resolved = DejavuThemeTokens.of(
        tester.element(find.byType(Scaffold).first),
      );
      expect(resolved.bgCanvas, DejavuThemeTokens.xuanQi.bgCanvas);

      // Explicit songYan -> songYan dark theme
      await container
          .read(appSettingsProvider.notifier)
          .updateAppearance(themePreference: DejavuThemePreference.songYan);
      await tester.pumpAndSettle();
      resolved = DejavuThemeTokens.of(
        tester.element(find.byType(Scaffold).first),
      );
      expect(resolved.bgCanvas, DejavuThemeTokens.songYan.bgCanvas);
      expect(resolved.accentPrimary, DejavuThemeTokens.songYan.accentPrimary);
    },
  );

  testWidgets(
    'minimap navigation settings persist and stay synchronized between AppearanceSettingsPanel and Aa typography sheet',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: MemorySecretStore(),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      // Verify defaults.
      var state = container.read(appSettingsProvider);
      expect(state.readerMinimapEnabled, isTrue);
      expect(state.readerMinimapDesktopMode, ReaderMinimapDesktopMode.always);
      expect(state.readerMinimapDwellPrefetch, isTrue);

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1000, 900);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: Builder(
                builder: (context) => SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      ElevatedButton(
                        key: const Key('open_aa_sheet_btn'),
                        onPressed: () => showEditorialTypographySheet(context),
                        child: const Text('Aa'),
                      ),
                      const AppearanceSettingsPanel(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Switch to 行为、微图与扩展 tab, toggle desktop mode to hover and disable dwell prefetch.
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('appearance_subtab_control')),
          matching: find.text('行为、微图与扩展'),
        ),
      );
      await tester.pumpAndSettle();
      final hoverSegment = find.descendant(
        of: find.byKey(const ValueKey<String>('settings_minimap_desktop_mode')),
        matching: find.text('默认隐藏 · 悬停唤出'),
      );
      await tester.ensureVisible(hoverSegment);
      await tester.tap(hoverSegment);
      await tester.pumpAndSettle();

      final dwellSwitch = find.byKey(
        const ValueKey<String>('settings_minimap_dwell_prefetch_switch'),
      );
      await tester.ensureVisible(dwellSwitch);
      await tester.tap(dwellSwitch);
      await tester.pumpAndSettle();

      expect(
        prefs.getString('readerMinimapDesktopMode'),
        ReaderMinimapDesktopMode.hover.name,
      );
      expect(prefs.getBool('readerMinimapDwellPrefetch'), isFalse);

      // 2. Open Aa desktop popover, switch to 配图与微图 tab, verify desktop hover
      // mode is synced, and toggle master switch off from Aa popover.
      final openBtn = find.byKey(const Key('open_aa_sheet_btn'));
      await tester.ensureVisible(openBtn);
      await tester.tap(openBtn);
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('aa_drawer_tab_control')),
          matching: find.text('配图与微图'),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('aa_minimap_desktop_mode_badge')),
            )
            .data,
        '悬停',
      );

      final aaEnabledTile = find.byKey(const Key('aa_minimap_enabled_tile'));
      await tester.ensureVisible(aaEnabledTile);
      await tester.tap(aaEnabledTile);
      await tester.pumpAndSettle();

      expect(prefs.getBool('readerMinimapEnabled'), isFalse);

      // 3. Also verify mobile compact sheet shows dwell prefetch switch synced.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('aa_desktop_popover_card')), findsNothing);
      tester.view.physicalSize = const Size(412, 840);
      await tester.pumpAndSettle();
      await tester.ensureVisible(openBtn);
      await tester.pumpAndSettle();
      await tester.tap(openBtn);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('aa_desktop_popover_card')), findsNothing);
      expect(find.byKey(const Key('aa_mobile_bottom_sheet')), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('aa_drawer_tab_control')),
          matching: find.text('配图与微图'),
        ),
      );
      await tester.pumpAndSettle();
      final aaDwellSwitch = tester.widget<EditorialSwitch>(
        find.byKey(const ValueKey<String>('aa_minimap_dwell_prefetch_switch')),
      );
      expect(aaDwellSwitch.value, isFalse);

      // Reload provider from SharedPreferences to verify full persistence.
      container.invalidate(appSettingsProvider);
      state = container.read(appSettingsProvider);
      expect(state.readerMinimapEnabled, isFalse);
      expect(state.readerMinimapDesktopMode, ReaderMinimapDesktopMode.hover);
      expect(state.readerMinimapDwellPrefetch, isFalse);
    },
  );

  testWidgets(
    'PromptWorkshop passes dual-platform narrow 320px/1.5x mobile push & desktop 3-theme walkthrough with zero overflow',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'enabledRootBoardsBySite': '{"4d4y":["2","6"]}',
      });
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final adapter = _SettingsStubAdapter();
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
        avatarCache: AvatarDiskCache(null),
        prefs: prefs,
        secretStore: MemorySecretStore(),
      );
      addTearDown(scheduler.close);

      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: deps.secretStore,
            ),
          ),
        ],
      );

      // 1. Mobile Compact 320px @ 1.5x text scale push-page walkthrough across SongYan dark theme
      await tester.binding.setSurfaceSize(const Size(320, 680));
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(() => tester.binding.setSurfaceSize(null));
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.songYan),
            home: const AiEngineSettingsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settings_list_models')), findsOneWidget);
      expect(find.byType(ModelPricePanel), findsNothing);

      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('ai_settings_subtab_control')),
          matching: find.text('联网与提示词'),
        ),
      );
      await tester.pumpAndSettle();

      final openWorkshop = find.text('提示词工坊 · 已自定义 0/38 项');
      await tester.ensureVisible(openWorkshop);
      await tester.tap(openWorkshop);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('AI 提示词工坊'), findsWidgets);

      // Search for forum_sync on 320px narrow screen & verify zero overflow
      final search = find.byKey(const Key('prompt_workshop_search'));
      await tester.ensureVisible(search);
      await tester.enterText(search, 'forum_sync');
      await tester.pumpAndSettle();
      expect(find.textContaining('不在筛选结果中'), findsOneWidget);
      final listToolBtn = find.widgetWithText(
        EditorialButton,
        '工具 · forum_sync（远端同步）',
      );
      await tester.ensureVisible(listToolBtn);
      await tester.tap(listToolBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('高级工具定义'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Unlock schema, verify invalid schema blocks both Save and Preview, then valid schema saves
      final schemaSwitch = find.byKey(
        const Key('prompt_workshop_schema_switch'),
      );
      await tester.ensureVisible(schemaSwitch);
      await tester.tap(schemaSwitch);
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认解锁'));
      await tester.pumpAndSettle();

      final schemaEditor = find.byKey(
        const Key('prompt_workshop_schema_editor'),
      );
      await tester.ensureVisible(schemaEditor);
      await tester.enterText(schemaEditor, '{"type":"array"}');
      await tester.pump();
      expect(
        tester
            .widget<EditorialButton>(find.widgetWithText(EditorialButton, '保存'))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<EditorialButton>(
              find.widgetWithText(EditorialButton, '预览最终拼装'),
            )
            .onPressed,
        isNull,
      );

      // Insert {{board_list}} into focused schema editor, then fix to valid JSON & preview
      await tester.enterText(
        schemaEditor,
        '{"type":"object","properties":{"board_id":{"type":"string","description":"可用：{{board_list}}"}},"required":["board_id"]}',
      );
      await tester.pump();
      expect(find.textContaining('JSON Schema 校验失败'), findsNothing);
      final previewBtn = find.widgetWithText(EditorialButton, '预览最终拼装');
      await tester.ensureVisible(previewBtn);
      await tester.tap(previewBtn);
      await tester.pumpAndSettle();
      expect(find.text('工具定义预览'), findsOneWidget);
      expect(find.textContaining('2 (Discovery)'), findsOneWidget);
      expect(tester.takeException(), isNull);
      Navigator.of(tester.element(find.byType(SelectableText).last)).pop();
      await tester.pumpAndSettle();

      // Save and verify back navigation updates mobile AI Engine count
      final saveBtn = find.widgetWithText(EditorialButton, '保存');
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('提示词工坊 · 已自定义 1/38 项'), findsOneWidget);

      // 2. Desktop Expanded 1280x820 walkthrough on XuanQi dark theme + trade extension toggle
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await tester.binding.setSurfaceSize(const Size(1280, 820));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi),
            home: Scaffold(
              body: SettingsPage(
                onLoggedOut: () {},
                providerBuilder: (_) => _SettingsStubLlm(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final desktopAiMenu = find.byKey(const Key('me_menu_ai'));
      await tester.ensureVisible(desktopAiMenu);
      await tester.pumpAndSettle();
      await tester.tap(desktopAiMenu);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('ai_settings_subtab_control')),
          matching: find.text('联网与提示词'),
        ),
      );
      await tester.pumpAndSettle();
      final desktopWorkshop = find.text('提示词工坊 · 已自定义 1/38 项');
      await tester.ensureVisible(desktopWorkshop);
      await tester.pumpAndSettle();
      await tester.tap(desktopWorkshop);
      await tester.pumpAndSettle();

      // Filter "仅看已自定义 (1)" should surface the saved tool override
      final onlyCustom = find.text('仅看已自定义 (1)');
      await tester.ensureVisible(onlyCustom);
      await tester.tap(onlyCustom);
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(EditorialButton, '工具 · forum_sync（远端同步） · 已自定义'),
        findsOneWidget,
      );

      // Disable trade extension live -> count drops from 38 to 37 cleanly
      await container
          .read(appSettingsProvider.notifier)
          .setTradeExtensionEnabled(false);
      await tester.pumpAndSettle();
      expect(find.text('已自定义 1/37 项'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // Verify full assembled system prompt overview sheet (scenarios + web modes + tool schemas)
      final fullPreviewBtn = find.byKey(
        const Key('prompt_workshop_full_preview_btn'),
      );
      await tester.ensureVisible(fullPreviewBtn);
      await tester.tap(fullPreviewBtn);
      await tester.pumpAndSettle();
      expect(find.text('全量系统提示词总览'), findsOneWidget);
      expect(
        tester
            .widget<SelectableText>(
              find.byKey(const Key('full_assembly_preview_text')),
            )
            .data,
        contains('【VFS / SQL / Shell 工具协作规范】'),
      );
      expect(
        tester
            .widget<SelectableText>(
              find.byKey(const Key('full_assembly_preview_text')),
            )
            .data,
        contains('【联网检索已开启 · 证据优先级】'),
      );
      await tester.tap(find.byKey(const Key('full_preview_toggle_tools')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<SelectableText>(
              find.byKey(const Key('full_assembly_preview_text')),
            )
            .data,
        contains('附加 Agent 工具清单'),
      );
      Navigator.of(tester.element(find.byType(SelectableText).last)).pop();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(db.close);
      container.dispose();
    },
  );

  testWidgets(
    'Plan C quick-control strip, keyword search routing, GitHub heatmap & Zeitgeber 24h readout work cleanly on desktop and 320dp 1.5x narrow screens',
    (tester) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final yesterday = DateTime(today.year, today.month, today.day - 1);
      final twoDaysAgo = DateTime(today.year, today.month, today.day - 2);
      SharedPreferences.setMockInitialValues(<String, Object>{
        'llmModel': 'gpt-6.1-terra',
        'llmBaseUrl': 'https://api.openai.com/v1',
        'dailyTokenLimit': 10000,
        'monthlyTokenLimit': 20000,
      });
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final adapter = _SettingsStubAdapter();
      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      addTearDown(scheduler.close);
      final repo = ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: scheduler,
        reparser: const DiscuzIsolateReparser(useIsolate: false),
      );
      final statsStore = ProfileStatsStore(db);
      await statsStore.recordReadingActivity(
        siteId: '4d4y',
        at: DateTime(twoDaysAgo.year, twoDaysAgo.month, twoDaysAgo.day, 8, 15),
        openedDelta: 2,
        activeSecondsDelta: 300,
      );
      await statsStore.recordReadingActivity(
        siteId: '4d4y',
        at: DateTime(yesterday.year, yesterday.month, yesterday.day, 14, 20),
        openedDelta: 1,
        activeSecondsDelta: 180,
      );
      await statsStore.recordReadingActivity(
        siteId: '4d4y',
        at: DateTime(today.year, today.month, today.day, 22, 10),
        openedDelta: 4,
        activeSecondsDelta: 960,
      );
      final ledger = DriftUsageLedger(db);
      await ledger.record(
        UsageRecord(
          timestamp: DateTime(
            today.year,
            today.month,
            today.day,
            10,
            0,
          ).toUtc(),
          siteId: '4d4y',
          provider: 'openai',
          model: 'gpt-6.1-terra',
          feature: AiFeature.threadSummary,
          estimatedPromptTokens: 2000,
          promptTokens: 2400,
          completionTokens: 600,
          cachedTokens: 1200,
        ),
      );
      await ledger.record(
        UsageRecord(
          timestamp: DateTime(
            yesterday.year,
            yesterday.month,
            yesterday.day,
            11,
            0,
          ).toUtc(),
          siteId: '4d4y',
          provider: 'deepseek',
          model: 'deepseek-chat',
          feature: AiFeature.threadQa,
          estimatedPromptTokens: 1000,
          promptTokens: 1000,
          completionTokens: 500,
          cachedTokens: 200,
        ),
      );
      await ledger.record(
        UsageRecord(
          timestamp: DateTime(
            today.year,
            today.month,
            today.day,
            12,
            0,
          ).toUtc(),
          siteId: '4d4y',
          provider: 'openai',
          model: 'gpt-6.1-terra',
          feature: AiFeature.debugProbe,
          estimatedPromptTokens: 100,
          promptTokens: 100,
          completionTokens: 50,
        ),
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
        usageLedger: ledger,
        cacheEvictor: CacheEvictor(db),
        historyPruner: HistoryPruner(db),
        avatarCache: AvatarDiskCache(null),
        profileStatsStore: statsStore,
        prefs: prefs,
        secretStore: MemorySecretStore(),
      );
      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: deps.secretStore,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.binding.setSurfaceSize(const Size(1200, 960));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Consumer(
            builder: (context, ref, _) {
              final s = ref.watch(appSettingsProvider);
              final tokens = switch (s.themePreference) {
                DejavuThemePreference.songYan => DejavuThemeTokens.songYan,
                DejavuThemePreference.xuanQi => DejavuThemeTokens.xuanQi,
                _ => DejavuThemeTokens.xuanPaper,
              };
              return MaterialApp(
                theme: DejavuThemeFactory.materialTheme(
                  tokens,
                  bodyFontSize: s.bodyFontSize,
                  readingRhythm: s.readingRhythm,
                  useSerifHeadings: s.useSerifHeadings,
                ),
                home: Scaffold(body: SettingsPage(onLoggedOut: () {})),
              );
            },
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pumpAndSettle();

      // 1. GitHub heatmap: streak summary & click cell updates readout bar
      expect(find.byKey(const Key('heatmap_streak_summary')), findsOneWidget);
      expect(find.textContaining('连续阅读 3 天'), findsOneWidget);
      final twoDaysKey = ProfileStatsStore.formatLocalDateKey(twoDaysAgo);
      final targetCell = find.byKey(
        ValueKey<String>('heatmap_cell_$twoDaysKey'),
      );
      await tester.ensureVisible(targetCell);
      await tester.tap(targetCell);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('heatmap_readout_bar')),
          matching: find.textContaining(twoDaysKey),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('heatmap_readout_bar')),
          matching: find.textContaining('2 帖'),
        ),
        findsOneWidget,
      );

      // 2. Zeitgeber 24h circadian rhythm: tap 08:00 bar updates readout bar
      final bar8 = find.byKey(const ValueKey<String>('circadian_bar_8'));
      await tester.ensureVisible(bar8);
      await tester.tap(bar8);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('circadian_readout_bar')),
          matching: find.textContaining('08:00–09:00 · 晨间'),
        ),
        findsOneWidget,
      );

      // 3. Plan C 2x2 quick strip: theme swatch, font step, AI toggle, budget tile jump
      await tester.tap(find.byKey(const Key('quick_theme_songYan')));
      await tester.pumpAndSettle();
      expect(
        container.read(appSettingsProvider).themePreference,
        DejavuThemePreference.songYan,
      );

      final beforeSize = container.read(appSettingsProvider).bodyFontSize;
      await tester.tap(find.byKey(const Key('quick_font_inc')));
      await tester.pumpAndSettle();
      expect(
        container.read(appSettingsProvider).bodyFontSize,
        closeTo(beforeSize + 0.5, 0.01),
      );

      await tester.tap(find.byKey(const Key('quick_ai_switch')));
      await tester.pumpAndSettle();
      expect(container.read(appSettingsProvider).aiEnabled, isFalse);
      expect(prefs.getBool('aiEnabled'), isFalse);
      await tester.tap(find.byKey(const Key('quick_ai_switch')));
      await tester.pumpAndSettle();
      expect(container.read(appSettingsProvider).aiEnabled, isTrue);

      // Tap budget quick tile -> jumps straight to AI Engine -> Usage & Budget tab!
      await tester.tap(find.byKey(const Key('quick_tile_budget')));
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();
      expect(container.read(meWorkspaceSectionProvider), MeWorkspaceSection.ai);
      expect(
        container.read(aiSettingsTabProvider),
        AiSettingsTab.usageAndBudget,
      );

      // 4. Upgraded Usage Ledger interactions: range switch, inline budget/pricing edit, 14d bar tap, feature/model toggle, 0-item collapse
      expect(find.byKey(const Key('usage_kpi_total_tokens')), findsOneWidget);
      expect(find.text('未设单价'), findsOneWidget);
      await tester.tap(find.byKey(const Key('usage_quick_set_pricing')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('usage_input_price_field')),
        '2.0',
      );
      await tester.enterText(
        find.byKey(const Key('usage_output_price_field')),
        '8.0',
      );
      await tester.tap(find.byKey(const Key('usage_apply_guardrails')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('usage_kpi_cost')), findsOneWidget);
      expect(find.text('预算护栏与单价已实时生效'), findsOneWidget);

      // Switch range to 今日 -> totalTokens updates to today's sum (3150)
      await tester.ensureVisible(
        find.byKey(const Key('usage_time_range_control')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('usage_time_range_control')),
          matching: find.text('今日'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(find.byKey(const Key('usage_kpi_total_tokens')))
            .data,
        '3,150',
      );

      // Tap 14d bar index 12 (yesterday) -> readout updates
      final dayBar = find.byKey(const ValueKey<String>('usage_day_bar_12'));
      await tester.ensureVisible(
        find.byKey(const Key('usage_toggle_guardrails_editor')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('usage_toggle_guardrails_editor')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(dayBar);
      await tester.pumpAndSettle();
      await tester.tap(dayBar);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('usage_trend_readout')),
          matching: find.textContaining(
            ProfileStatsStore.formatLocalDateKey(yesterday),
          ),
        ),
        findsOneWidget,
      );

      // debugProbe hidden by default, revealed when toggling Show All
      expect(find.text('调试探针'), findsNothing);
      final toggleZero = find.byKey(const Key('usage_toggle_zero_features'));
      await tester.ensureVisible(toggleZero);
      await tester.pumpAndSettle();
      await tester.tap(toggleZero);
      await tester.pumpAndSettle();
      expect(find.text('调试探针'), findsOneWidget);

      // Switch breakdown to 按模型对比
      final modelTab = find.descendant(
        of: find.byKey(const Key('usage_breakdown_tab_control')),
        matching: find.text('按模型对比'),
      );
      await tester.ensureVisible(modelTab);
      await tester.pumpAndSettle();
      await tester.tap(modelTab);
      await tester.pumpAndSettle();
      expect(find.text('gpt-6.1-terra'), findsWidgets);

      // 5. Keyword search filters domains and jumps directly to matched sub-tab ("微图" -> behaviorAndExtensions)
      final searchInput = find.byKey(const Key('settings_keyword_search'));
      final ocrMenu = find.byKey(const Key('me_menu_on_device'));
      expect(
        tester.getTopLeft(ocrMenu).dy,
        lessThan(tester.getTopLeft(find.byKey(const Key('me_menu_ai'))).dy),
      );
      await tester.enterText(searchInput, 'OCR');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('me_menu_ai')), findsNothing);
      await tester.ensureVisible(ocrMenu);
      await tester.tap(ocrMenu);
      await tester.pumpAndSettle();
      expect(
        container.read(meWorkspaceSectionProvider),
        MeWorkspaceSection.onDevice,
      );
      expect(find.byKey(const Key('device_hub')), findsOneWidget);
      expect(find.text('内置测试图'), findsNothing);
      for (final term in ['图片识别', '本机文字识别', '选字', '图片文字']) {
        await tester.enterText(searchInput, term);
        await tester.pumpAndSettle();
        expect(find.textContaining('直达 · 端侧智能'), findsOneWidget);
      }
      await tester.tap(find.byKey(const Key('device_open_ocr')));
      await tester.pumpAndSettle();
      expect(find.text('样图试跑与自检'), findsOneWidget);
      expect(find.text('模型包明细与存储管理'), findsOneWidget);
      expect(find.text('下载'), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('ocr_models_toggle')));
      await tester.tap(find.byKey(const Key('ocr_models_toggle')));
      await tester.pumpAndSettle();
      expect(find.text('下载'), findsNWidgets(2));
      await tester.enterText(searchInput, '微图');
      await tester.pumpAndSettle();
      expect(find.textContaining('直达 · 行为、微图与扩展'), findsOneWidget);
      expect(find.byKey(const Key('me_menu_storage')), findsNothing);
      await tester.tap(find.byKey(const Key('me_menu_appearance')));
      await tester.pumpAndSettle();
      expect(
        container.read(appearanceSettingsTabProvider),
        AppearanceSettingsTab.behaviorAndExtensions,
      );

      // Clear search & verify Mode 3 live merge gallery toggle
      await tester.enterText(searchInput, '');
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('appearance_subtab_control')),
          matching: find.text('排印与实时预览'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('specimen_gallery_merged')), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('typography_drawer_tabs')),
          matching: find.text('配图排布'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('merge_consecutive_images_switch')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('specimen_gallery_single_column')),
        findsOneWidget,
      );

      // 6. Narrow 320dp + 1.5x text scale check on mobile dossier & footprint -> zero overflow
      container
          .read(meWorkspaceSectionProvider.notifier)
          .set(MeWorkspaceSection.overview);
      await tester.binding.setSurfaceSize(const Size(320, 720));
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Navigate into FootprintPage at 320dp + 1.5x -> verify symmetrical toolbar & zero overflow
      container
          .read(meWorkspaceSectionProvider.notifier)
          .set(MeWorkspaceSection.footprint);
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('footprint_filter_btn')), findsOneWidget);
      expect(find.byKey(const Key('footprint_sort_toggle')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Open mobile adaptive filter sheet at 320dp + 1.5x -> zero overflow
      await tester.tap(find.byKey(const Key('footprint_filter_btn')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('footprint_filter_all_status')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(db.close);
    },
  );

  testWidgets(
    'MemberDossierView 3-Tab flow: Overview baseline, Local Posts filter/search/jump, 3 themes & 320dp+1.5x zero overflow, desktop 680px expand & Esc close',
    (tester) async {
      final now = DateTime.now().toUtc();
      SharedPreferences.setMockInitialValues(<String, Object>{
        'llmBaseUrl': 'https://api.example.com/v1',
        'llmModel': 'gpt-6.1-terra',
        'llmApiKey': 'sk-test-1234',
      });
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync('dejavu_dossier_3tab_');
      addTearDown(() => tmp.deleteSync(recursive: true));

      // Seed 2 threads & 3 cached posts (1 OP + 2 replies across 2 boards)
      await db
          .into(db.threadMetaTable)
          .insert(
            ThreadMetaTableCompanion.insert(
              siteId: '4d4y',
              threadId: 't_kb',
              boardId: '2',
              title: '机械键盘选购心得',
              authorName: 'buskin',
              authorId: '519842',
              createdDateMs: now.millisecondsSinceEpoch,
              lastPostAtMs: now.millisecondsSinceEpoch,
              lastPosterName: 'buskin',
              fetchedAtMs: now.millisecondsSinceEpoch,
            ),
          );
      await db
          .into(db.threadMetaTable)
          .insert(
            ThreadMetaTableCompanion.insert(
              siteId: '4d4y',
              threadId: 't_cam',
              boardId: '6',
              title: '出 Sony A7C2 银色',
              authorName: 'seller',
              authorId: '888',
              createdDateMs: now.millisecondsSinceEpoch,
              lastPostAtMs: now.millisecondsSinceEpoch,
              lastPosterName: 'buskin',
              fetchedAtMs: now.millisecondsSinceEpoch,
            ),
          );
      await db
          .into(db.postCacheTable)
          .insert(
            PostCacheTableCompanion.insert(
              siteId: '4d4y',
              postId: 'p_op1',
              threadId: 't_kb',
              sortKey: 1,
              floor: const Value(1),
              authorName: 'buskin',
              authorId: '519842',
              postedAtMs: now
                  .subtract(const Duration(hours: 2))
                  .millisecondsSinceEpoch,
              rawHtml: '',
              contentJson: ContentCodec.encode(
                Content([
                  TextBlock([const TextRun('静电容和机械轴各有所长，推荐先试打字手感。')]),
                ]),
              ),
              parserVersion: 3,
              contentHash: 'h_op1',
              fetchedAtMs: now.millisecondsSinceEpoch,
            ),
          );
      await db
          .into(db.postCacheTable)
          .insert(
            PostCacheTableCompanion.insert(
              siteId: '4d4y',
              postId: 'p_rep1',
              threadId: 't_cam',
              sortKey: 4,
              floor: const Value(4),
              authorName: 'buskin',
              authorId: '519842',
              postedAtMs: now
                  .subtract(const Duration(hours: 1))
                  .millisecondsSinceEpoch,
              rawHtml: '',
              contentJson: ContentCodec.encode(
                Content([
                  QuoteBlock([
                    TextBlock([const TextRun('快门数 800 次，带原盒')]),
                  ], authorName: 'seller'),
                  TextBlock([const TextRun('请问机身有没有磕碰，支持顺丰保价吗？')]),
                ]),
              ),
              parserVersion: 3,
              contentHash: 'h_rep1',
              fetchedAtMs: now.millisecondsSinceEpoch,
            ),
          );

      final adapter = _SettingsStubAdapter(
        profiles: <String, UserProfile>{
          '519842': UserProfile(
            userId: '519842',
            username: 'buskin',
            fetchedAt: now,
            userGroup: '中级会员',
            postCount: 412,
            onlineHours: 320,
          ),
        },
      );
      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      addTearDown(scheduler.close);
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
      );
      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: deps.secretStore,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      ThreadSelection? jumped;

      // 1. Desktop 1280px drawer -> expand to 680px -> Local Posts filter/search/jump -> Esc close
      await tester.binding.setSurfaceSize(const Size(1280, 860));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: EditorialButton(
                    key: const Key('open_member_dossier_btn'),
                    label: '打开档案',
                    onPressed: () => unawaited(
                      showMemberDossier(
                        ctx,
                        userId: '519842',
                        username: 'buskin',
                        onOpenThread: (s) => jumped = s,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('open_member_dossier_btn')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();

      // Verify initial 420px drawer width and local baseline stats card
      expect(
        tester
            .getSize(find.byKey(const Key('member_dossier_desktop_drawer')))
            .width,
        closeTo(420, 1),
      );
      expect(find.byKey(const Key('member_local_stats_card')), findsOneWidget);

      // Toggle desktop expand -> 680px wide reading mode
      await tester.tap(find.byKey(const Key('member_dossier_toggle_expand')));
      await tester.pumpAndSettle();
      expect(
        tester
            .getSize(find.byKey(const Key('member_dossier_desktop_drawer')))
            .width,
        closeTo(680, 1),
      );

      // Switch to Local Posts tab -> compact identity strip appears, role filter & search work
      await tester.tap(find.byKey(const Key('member_dossier_tab_posts')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('member_dossier_compact_identity')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('member_cached_post_p_op1')), findsOneWidget);
      expect(
        find.byKey(const Key('member_cached_post_p_rep1')),
        findsOneWidget,
      );

      // Filter replies only
      await tester.tap(find.byKey(const Key('member_posts_role_reply')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('member_cached_post_p_op1')), findsNothing);
      expect(
        find.byKey(const Key('member_cached_post_p_rep1')),
        findsOneWidget,
      );

      // Search keyword matching quoted text
      await tester.enterText(
        find.byKey(const Key('member_posts_search_input')),
        '快门数 顺丰',
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('member_cached_post_p_rep1')),
        findsOneWidget,
      );

      // Open editorial anchored board filter popover on desktop and select Buy & Sell
      await tester.tap(find.byKey(const Key('member_posts_board_filter')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('member_posts_board_popover')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('member_posts_board_opt_6')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('member_cached_post_p_rep1')),
        findsOneWidget,
      );

      // Tap post row -> closes drawer and jumps to exact postId with spotlight enabled
      await tester.tap(find.byKey(const Key('member_cached_post_p_rep1')));
      await tester.pumpAndSettle();
      expect(jumped?.threadId, 't_cam');
      expect(jumped?.locator, const ContainingPost('p_rep1'));
      expect(jumped?.spotlightOnEnter, isTrue);

      // Reopen desktop drawer, focus Q&A input -> 1st Esc unfocuses input (keeps drawer), 2nd Esc closes drawer
      await tester.tap(find.byKey(const Key('open_member_dossier_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('member_dossier_tab_ai')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('member_ai_qa_input')));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('member_dossier_desktop_drawer')),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('member_dossier_desktop_drawer')),
        findsNothing,
      );

      // 1b. Mobile (<760px) DraggableScrollableSheet walkthrough across all 3 tabs + board filter sheet
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            key: const Key('mobile_dossier_app'),
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: EditorialButton(
                    key: const Key('open_member_dossier_mobile_btn'),
                    label: '打开移动档案',
                    onPressed: () => unawaited(
                      showMemberDossier(
                        ctx,
                        userId: '519842',
                        username: 'buskin',
                        onOpenThread: (s) => jumped = s,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('open_member_dossier_mobile_btn')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DraggableScrollableSheet), findsOneWidget);
      expect(find.byType(MemberDossierView), findsOneWidget);
      expect(
        find.byKey(const Key('member_dossier_toggle_expand')),
        findsNothing,
      );
      await tester.tap(find.byKey(const Key('member_dossier_tab_ai')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('member_dossier_tab_posts')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('member_posts_board_filter')));
      await tester.pumpAndSettle();
      expect(find.text('按版块筛选'), findsOneWidget);
      await tester.tap(find.byKey(const Key('member_posts_board_opt_all')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('member_dossier_close')));
      await tester.pumpAndSettle();
      expect(find.byType(DraggableScrollableSheet), findsNothing);

      // 2. Three themes (xuanPaper / songYan / xuanQi) at 320dp + 1.5x text scale -> zero overflow across all 3 tabs
      tester.view.physicalSize = const Size(320, 720);
      await tester.binding.setSurfaceSize(const Size(320, 720));
      for (final tokens in <DejavuThemeTokens>[
        DejavuThemeTokens.xuanPaper,
        DejavuThemeTokens.songYan,
        DejavuThemeTokens.xuanQi,
      ]) {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: DejavuThemeFactory.materialTheme(tokens),
              home: Builder(
                builder: (ctx) => MediaQuery(
                  data: MediaQuery.of(
                    ctx,
                  ).copyWith(textScaler: const TextScaler.linear(1.5)),
                  child: Scaffold(
                    body: MemberDossierView(
                      userId: '519842',
                      username: 'buskin',
                      onOpenThread: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const Key('member_dossier_tab_ai')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const Key('member_dossier_tab_posts')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(db.close);
    },
  );

  testWidgets(
    'dual-platform reader memory acceptance: legacy migration, 320dp 1.5x IME & 3-theme sheet, pinned cap/dedup, desktop live sync & PromptWorkshop preview',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'aiUserInterests': '旧版偏好：数码硬件\n旧版偏好：二手苹果',
      });
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync('dejavu_mem_accept_');
      final adapter = _SettingsStubAdapter();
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
      final livingStore = DriftLivingArtifactStore(db);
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
        secretStore: _FailingSecretStore(),
        supportDirPath: tmp.path,
      );
      addTearDown(() {
        scheduler.close();
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: deps.secretStore,
              supportDirPath: tmp.path,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      // 1) Concurrent single-flight migration absorbs legacy aiUserInterests once
      final settingsCtrl = container.read(appSettingsProvider.notifier);
      final migratedPair = await tester.runAsync(
        () => Future.wait<ReaderMemoryProfile>(<Future<ReaderMemoryProfile>>[
          loadReaderMemoryProfileWithMigration(
            store: livingStore,
            siteId: '4d4y',
            settingsController: settingsCtrl,
          ),
          loadReaderMemoryProfileWithMigration(
            store: livingStore,
            siteId: '4d4y',
            settingsController: settingsCtrl,
          ),
        ]),
      );
      expect(migratedPair!.first.pinnedInterests, <String>[
        '旧版偏好：数码硬件',
        '旧版偏好：二手苹果',
      ]);
      expect(prefs.getString('aiUserInterests'), isNull);

      // 2) Android Compact (320x640, 1.5x text scale, 260px IME keyboard) across all 3 themes
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);

      for (final tokens in const <DejavuThemeTokens>[
        DejavuThemeTokens.xuanPaper,
        DejavuThemeTokens.songYan,
        DejavuThemeTokens.xuanQi,
      ]) {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: DejavuThemeFactory.materialTheme(tokens),
              home: Builder(
                builder: (ctx) => MediaQuery(
                  data: MediaQuery.of(ctx).copyWith(
                    textScaler: const TextScaler.linear(1.5),
                    viewInsets: const EdgeInsets.only(bottom: 260),
                  ),
                  child: const Scaffold(
                    body: SingleChildScrollView(
                      padding: EdgeInsets.all(12),
                      child: AiEngineSettingsPanel(
                        initialTab: AiSettingsTab.webAndPrompts,
                        desktopSplit: false,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final expectedPinned = tokens == DejavuThemeTokens.xuanPaper
            ? 2
            : kMaxPinnedInterests;
        expect(find.textContaining('置顶 $expectedPinned 条'), findsOneWidget);

        // Open compact mobile sheet with simulated 260px soft keyboard
        final openBtn = find.byKey(const Key('settings_open_reader_memory'));
        await tester.ensureVisible(openBtn);
        await tester.tap(openBtn);
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('旧版偏好：数码硬件'), findsOneWidget);

        if (tokens == DejavuThemeTokens.xuanPaper) {
          // Duplicate feedback
          final pinInput = find.byKey(const Key('reader_memory_pin_input'));
          await tester.enterText(pinInput, '旧版偏好：数码硬件');
          await tester.tap(find.byKey(const Key('reader_memory_pin_add_btn')));
          await tester.pumpAndSettle();
          expect(find.text('该偏好已在置顶列表中'), findsOneWidget);

          // Fill up to kMaxPinnedInterests (8) and verify 9th refuses silent eviction
          for (var i = 3; i <= kMaxPinnedInterests; i++) {
            await tester.enterText(pinInput, '置顶条目$i');
            await tester.tap(
              find.byKey(const Key('reader_memory_pin_add_btn')),
            );
            await tester.pump();
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 25)),
            );
            await tester.pumpAndSettle();
          }
          await tester.enterText(pinInput, '第九条超限偏好');
          await tester.tap(find.byKey(const Key('reader_memory_pin_add_btn')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('reader_memory_pin_notice')),
            findsOneWidget,
          );
          final savedAfterCap = await tester.runAsync(
            () => livingStore.load('4d4y', ReaderMemoryProfile.artifactId),
          );
          expect(
            savedAfterCap!.payload.readerMemory!.pinnedInterests.length,
            kMaxPinnedInterests,
          );
          expect(
            savedAfterCap.payload.readerMemory!.pinnedInterests,
            contains('旧版偏好：二手苹果'),
          );
        }
        Navigator.of(
          tester.element(find.byKey(const Key('reader_memory_pin_input'))),
        ).pop();
        await tester.pumpAndSettle();
      }

      // 3) Linux Desktop Expanded (1440x900, desktopSplit: true):
      //    live stream sync from external mutation + PromptWorkshop full preview
      tester.view.physicalSize = const Size(1440, 900);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.songYan),
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(24),
                child: AiEngineSettingsPanel(
                  initialTab: AiSettingsTab.webAndPrompts,
                  desktopSplit: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // Simulate external mutation (e.g. from Intelligence Hub or Dream Proposal)
      await tester.runAsync(
        () => livingStore.save(
          const LivingArtifact(
            siteId: '4d4y',
            id: ReaderMemoryProfile.artifactId,
            kind: LivingArtifactKind.readerMemory,
            title: '阅读记忆档案',
            brief: '聚焦 NAS 与离线工具',
            payload: LivingArtifactPayload(
              readerMemory: ReaderMemoryProfile(
                summaryLine: '聚焦 NAS 与离线工具',
                revision: MemoryRevision(1, ['s1'], [], ReaderMemoryProfile()),
                pinnedInterests: <String>['静音 NAS'],
                stableInterests: <MemoryStableInterest>[
                  MemoryStableInterest(id: 's1', topic: '离线阅读', why: '多次深读'),
                ],
                explorationEdges: <MemoryExplorationEdge>[
                  MemoryExplorationEdge(
                    id: 'e1',
                    direction: '工业设计',
                    bridge: '延伸',
                  ),
                ],
                muteSignals: <MemoryMuteSignal>[
                  MemoryMuteSignal(id: 'm1', pattern: '纯水帖', reason: '秒关'),
                ],
                lastDreamedDateKey: '2026-12-14',
              ),
            ),
            createdAtMs: 1,
            updatedAtMs: 2,
          ),
        ),
      );
      container.read(readerMemoryRevisionProvider.notifier).bump();
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining(
          '新增 1 条 · 更新 0 条 · 置顶 1 条 · 稳定关注 1 条 · 破茧 1 条 · 降权 1 条 · 上次整理 2026-12-14',
        ),
        findsOneWidget,
      );

      // Open inline desktop PromptWorkshop and verify full-assembly preview slices
      await tester.tap(find.text('提示词工坊 · 已自定义 0/37 项'));
      await tester.pumpAndSettle();
      final fullBtn = find.text('查看全量拼装');
      await tester.ensureVisible(fullBtn);
      await tester.tap(fullBtn);
      await tester.pumpAndSettle();
      // Default scenario is 综合脉络 (summaryStandard) -> no <reader_memory>
      final previewFinder = find.byKey(const Key('full_assembly_preview_text'));
      expect(
        tester.widget<SelectableText>(previewFinder).data,
        isNot(contains('<reader_memory>')),
      );
      expect(find.textContaining('不注入记忆'), findsOneWidget);

      // Switch to 追问本帖 (threadQa) -> Core <reader_memory> tail-mounted
      final qaScene = find.widgetWithText(EditorialButton, '追问本帖').last;
      await tester.ensureVisible(qaScene);
      await tester.tap(qaScene);
      await tester.pumpAndSettle();
      final qaPrompt = tester.widget<SelectableText>(previewFinder).data!;
      expect(qaPrompt, endsWith('</reader_memory>'));
      expect(qaPrompt, contains('静音 NAS'));
      expect(qaPrompt, isNot(contains('破茧方向')));

      // Switch to 追平总编简报 (dailyCatchupBrief) -> Full <reader_memory> tail-mounted
      final briefScene = find.widgetWithText(EditorialButton, '追平总编简报').last;
      await tester.ensureVisible(briefScene);
      await tester.tap(briefScene);
      await tester.pumpAndSettle();
      final briefPrompt = tester.widget<SelectableText>(previewFinder).data!;
      expect(briefPrompt, endsWith('</reader_memory>'));
      expect(briefPrompt, contains('静音 NAS'));
      expect(briefPrompt, contains('破茧方向'));
      expect(briefPrompt, contains('秒关降权'));

      // Switch to 人物画像 (memberProfile) -> strictly objective, no <reader_memory>
      final memberScene = find.widgetWithText(EditorialButton, '人物画像').last;
      await tester.ensureVisible(memberScene);
      await tester.tap(memberScene);
      await tester.pumpAndSettle();
      expect(
        tester.widget<SelectableText>(previewFinder).data!,
        isNot(contains('<reader_memory>')),
      );

      Navigator.of(tester.element(previewFinder)).pop();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(db.close);
    },
  );
}

final class _PassThroughHttpOverrides extends HttpOverrides {}
