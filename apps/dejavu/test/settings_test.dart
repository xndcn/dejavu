import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/reader/thread_reader_pane.dart';
import 'package:dejavu/features/settings/settings_page.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
    TransferProgressCallback? onProgress,
  }) => throw UnimplementedError();
  @override
  Future<ThreadPage> fetchThreadPage(String threadId, PageLocator at) async {
    if (threadPage != null) return threadPage!;
    throw UnimplementedError();
  }

  @override
  Future<UserProfile> fetchUserProfile(String userId) async {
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
  }) async {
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

void main() {
  testWidgets(
    'SettingsPage handles libsecret fallback dialog, tests connection, exports RFC 4180 CSV, and clears cache without losing read progress',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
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
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.paper),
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

      // Save with failing libsecret -> explicit fallback dialog -> choose 0600 file!
      await tester.enterText(
        find.byKey(const Key('settings_api_key')),
        'sk-test-1234',
      );
      await tester.ensureVisible(find.byKey(const Key('settings_save_llm')));
      await tester.tap(find.byKey(const Key('settings_save_llm')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('系统密钥环不可用'), findsOneWidget);
      await tester.tap(find.byKey(const Key('fallback_file_0600')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        container.read(appSettingsProvider).secretFallbackMode,
        SecretFallbackMode.file0600,
      );
      expect(File('${tmp.path}/llmApiKey.secret').existsSync(), isTrue);

      // Export RFC 4180 CSV inside AI & Usage Ledger panel
      await tester.ensureVisible(find.byKey(const Key('export_usage_csv')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('export_usage_csv')));
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 25));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
        if (find
            .textContaining('已导出 RFC 4180 CSV', skipOffstage: false)
            .evaluate()
            .isNotEmpty) {
          break;
        }
      }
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
      SharedPreferences.setMockInitialValues(<String, Object>{});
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
                  DejavuThemeTokens.paper,
                  bodyFontSize: s.bodyFontSize,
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

      // Toggle off serif headings via the EditorialSwitch on the heading row
      await tester.tap(find.byType(EditorialSwitch).first);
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
        lastReadPostId: 'p1',
        lastReadSortKey: 1,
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

      ThreadSelection? openedSelection;
      await tester.binding.setSurfaceSize(const Size(412, 915));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.paper),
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

      // Verify 4D4Y self profile & local telemetry
      expect(find.text('testuser'), findsOneWidget);
      expect(find.text('57'), findsOneWidget);
      expect(find.text('224h'), findsOneWidget);
      expect(find.text('24 小时阅读节律'), findsOneWidget);
      expect(find.text('深度评测：Linux 桌面主力三年体验'), findsOneWidget);

      // Drill down into FootprintPage and open thread
      await tester.ensureVisible(
        find.byKey(const Key('me_open_all_footprint')),
      );
      await tester.tap(find.byKey(const Key('me_open_all_footprint')));
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(find.text('全部阅读足迹'), findsOneWidget);
      await tester.tap(find.text('深度评测：Linux 桌面主力三年体验'));
      await tester.pumpAndSettle();
      expect(openedSelection?.threadId, 't_read_1');

      // Drill down into Appearance secondary page on mobile
      await tester.scrollUntilVisible(
        find.byKey(const Key('me_menu_appearance')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('me_menu_appearance')));
      await tester.pumpAndSettle();
      expect(find.text('DISCOVERY · 实时排印标本'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => db.close());
      container.dispose();
      await tester.binding.setSurfaceSize(null);
    },
  );

  testWidgets(
    'tapping a floor avatar opens MemberDossier with instant preview, local intersection, remote threads, and Only-Author filter',
    (tester) async {
      final now = DateTime.now().toUtc();
      SharedPreferences.setMockInitialValues(<String, Object>{});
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
            totalPages: 1,
            totalCount: 1,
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

      await tester.binding.setSurfaceSize(const Size(1100, 900));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.paper),
            home: const Scaffold(
              body: ThreadReaderPane(
                selection: ThreadSelection(
                  threadId: '3259384',
                  locator: PageNumber(1),
                ),
                isWide: true,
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

      // Tap #2 floor author avatar (buskin)
      await tester.tap(find.byKey(const ValueKey<String>('floor_avatar_102')));
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();

      // Verify Member Dossier rendered 4D4Y profile + local Buy & Sell intersection
      expect(find.text('MEMBER DOSSIER · 4D4Y'), findsOneWidget);
      expect(find.text('412'), findsOneWidget);
      expect(find.text('[已出] ThinkPad X1 Nano ¥4500'), findsOneWidget);

      // Load TA's remote threads
      await tester.tap(find.byKey(const Key('member_dossier_load_threads')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();
      expect(find.text('[出] Sony A7C2 银色 ¥11200 包邮'), findsOneWidget);

      // Tap "本帖只看 TA" -> closes drawer & filters thread to only buskin's floor!
      await tester.tap(find.byKey(const Key('member_dossier_only_author')));
      await tester.pumpAndSettle();

      expect(find.text('二楼路人回复内容'), findsOneWidget);
      expect(find.text('楼主正文内容'), findsNothing);
      expect(find.text('只看 buskin ×'), findsOneWidget);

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
  );
}
