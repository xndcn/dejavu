import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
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

class _SettingsStubAdapter implements ForumAdapter {
  bool loggedOut = false;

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
  Future<ThreadPage> fetchThreadPage(String threadId, PageLocator at) =>
      throw UnimplementedError();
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

      await tester.binding.setSurfaceSize(const Size(900, 1200));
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

      // Export RFC 4180 CSV
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('export_usage_csv')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('export_usage_csv')));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 25));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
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

      // Clear post cache preserves read_state!
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('settings_clear_cache')));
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
}
